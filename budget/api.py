from dataclasses import asdict, is_dataclass
from functools import wraps
import logging
import base64
import json
import secrets
from datetime import timedelta

from django.contrib.auth import authenticate, login, logout
from django.contrib.auth.forms import PasswordChangeForm
from django.contrib.auth.models import User
from django.core.mail import EmailMessage
from django.db.models import F, Sum
from django.http import HttpResponseNotAllowed, JsonResponse
from django.conf import settings
from django.middleware.csrf import get_token
from django.views.decorators.csrf import ensure_csrf_cookie
from django.views.decorators.http import require_GET, require_POST
from django.db.models.functions import Abs
from django.utils import timezone

from budget.forms import (
    BalanceForm,
    BudgetMonthForm,
    CategoryBudgetUpdateForm,
    CustomCategoryBudgetForm,
    DailyExpenseForm,
    InputBalanceForm,
    MainBalanceUpdateForm,
    PeriodBudgetForm,
    SubBalanceCategoryForm,
    SubBalanceForm,
    SubBalanceTransactionForm,
    UnexpectedMoneyForm,
    UserRegistrationForm,
)
from budget.models import (
    Balance,
    BudgetCategory,
    BudgetMonth,
    CategoryGroupFeedback,
    CategoryGroupReview,
    DailyExpense,
    GuestImportLog,
    InputBalance,
    PocketUser,
    PasskeyCredential,
    PasskeyRegistrationChallenge,
    PushDevice,
    SubBalance,
)
from budget.services.report_service import generate_monthly_report
from budget.services.automated_email_service import send_category_report_email
from budget.services.email_service import (
    send_monthly_report_email,
    send_sub_balance_report_email,
)
from budget.services.how_much_service import build_how_much_analysis

logger = logging.getLogger(__name__)


def api_login_required(view):
    @wraps(view)
    def wrapped(request, *args, **kwargs):
        if not request.user.is_authenticated:
            return JsonResponse({"error": "Authentication required."}, status=401)
        return view(request, *args, **kwargs)
    return wrapped


def _webauthn():
    try:
        from webauthn import (  # type: ignore[import-not-found]
            generate_authentication_options,
            generate_registration_options,
            options_to_json,
            verify_authentication_response,
            verify_registration_response,
        )
        from webauthn.helpers.structs import (  # type: ignore[import-not-found]
            AuthenticatorSelectionCriteria,
            PublicKeyCredentialDescriptor,
            ResidentKeyRequirement,
            AuthenticatorTransport,
            UserVerificationRequirement,
        )
    except ImportError:
        return None
    return (generate_registration_options, options_to_json,
            verify_registration_response, AuthenticatorSelectionCriteria,
            PublicKeyCredentialDescriptor, ResidentKeyRequirement, AuthenticatorTransport,
            UserVerificationRequirement, generate_authentication_options,
            verify_authentication_response)


def _android_passkey_origins():
    origins = []
    for fingerprint in getattr(settings, "WEBAUTHN_ANDROID_SHA256", ()):
        raw_hex = fingerprint.replace(":", "").strip()
        try:
            digest = bytes.fromhex(raw_hex)
        except ValueError:
            continue
        encoded = base64.urlsafe_b64encode(digest).decode().rstrip("=")
        origins.append(f"android:apk-key-hash:{encoded}")
    return origins


@require_GET
def assetlinks_json(request):
    """Serve Android Digital Asset Links for Credential Manager passkeys."""
    fingerprints = list(getattr(settings, "WEBAUTHN_ANDROID_SHA256", ()))
    package_name = getattr(
        settings, "ANDROID_PACKAGE_NAME", "com.example.flutter_application_1"
    )
    payload = [
        {
            "relation": [
                "delegate_permission/common.handle_all_urls",
                "delegate_permission/common.get_login_creds",
            ],
            "target": {
                "namespace": "android_app",
                "package_name": package_name,
                "sha256_cert_fingerprints": fingerprints,
            },
        }
    ]
    return JsonResponse(payload, safe=False)


@api_login_required
@require_GET
def passkey_registration_options(request):
    library = _webauthn()
    if library is None:
        return JsonResponse({"error": "Passkey support is not installed on the server."}, status=503)
    try:
        (
            generate,
            to_json,
            _,
            selection,
            descriptor,
            resident,
            transport,
            verification,
        ) = library[:8]
        challenge = secrets.token_bytes(32)
        encoded_challenge = base64.urlsafe_b64encode(challenge).decode().rstrip("=")
        PasskeyRegistrationChallenge.objects.update_or_create(
            user=request.user,
            defaults={"challenge": encoded_challenge, "expires_at": timezone.now() + timedelta(minutes=5)},
        )
        valid_transports = {entry.value for entry in transport}
        options = generate(
            rp_id=settings.WEBAUTHN_RP_ID,
            rp_name=settings.WEBAUTHN_RP_NAME,
            user_id=str(request.user.pk).encode(),
            challenge=challenge,
            user_name=request.user.get_username(),
            user_display_name=request.user.get_full_name() or request.user.get_username(),
            authenticator_selection=selection(
                resident_key=resident.REQUIRED,
                user_verification=verification.REQUIRED,
            ),
            exclude_credentials=[descriptor(
                id=base64.urlsafe_b64decode(item.credential_id + "=" * (-len(item.credential_id) % 4)),
                transports=[transport(value) for value in item.transports if value in valid_transports],
            ) for item in PasskeyCredential.objects.filter(user=request.user)],
        )
        return JsonResponse(json.loads(to_json(options)))
    except Exception:
        logger.exception("Failed to generate passkey registration options.")
        return JsonResponse(
            {"error": "Could not start passkey setup on the server. Please try again."},
            status=500,
        )


@require_GET
def passkey_authentication_options(request):
    library = _webauthn()
    if library is None:
        return JsonResponse({"error": "Passkey support is not installed on the server."}, status=503)
    try:
        generate = library[8]
        to_json = library[1]
        verification = library[7]
        challenge = secrets.token_bytes(32)
        request.session["passkey_authentication_challenge"] = {
            "challenge": base64.urlsafe_b64encode(challenge).decode().rstrip("="),
            "expires_at": (timezone.now() + timedelta(minutes=5)).timestamp(),
        }
        request.session.modified = True
        request.session.save()
        options = generate(
            rp_id=settings.WEBAUTHN_RP_ID,
            challenge=challenge,
            user_verification=verification.REQUIRED,
        )
        return JsonResponse(json.loads(to_json(options)))
    except Exception:
        logger.exception("Failed to generate passkey authentication options.")
        return JsonResponse(
            {"error": "Could not start passkey sign-in. Please try again."},
            status=500,
        )


@require_POST
def passkey_authenticate(request):
    library = _webauthn()
    if library is None:
        return JsonResponse({"error": "Passkey support is not installed on the server."}, status=503)
    challenge_record = request.session.pop("passkey_authentication_challenge", None)
    request.session.modified = True
    if (
        not isinstance(challenge_record, dict)
        or challenge_record.get("expires_at", 0) <= timezone.now().timestamp()
    ):
        return JsonResponse({"error": "Passkey sign-in expired. Start again."}, status=400)

    try:
        body = json.loads(request.body or b"{}")
        credential = body["credential"]
        if isinstance(credential, str):
            credential = json.loads(credential)
        encoded_id = credential.get("rawId") or credential.get("id")
        if not isinstance(encoded_id, str) or not encoded_id:
            return JsonResponse({"error": "Passkey credential is invalid."}, status=400)
        raw_id = base64.urlsafe_b64decode(encoded_id + "=" * (-len(encoded_id) % 4))
        credential_id = base64.urlsafe_b64encode(raw_id).decode().rstrip("=")
        passkey = PasskeyCredential.objects.select_related("user").filter(
            credential_id=credential_id
        ).first()
        if passkey is None or not passkey.user.is_active:
            return JsonResponse({"error": "No active account matches this passkey."}, status=401)

        verify = library[9]
        encoded_challenge = challenge_record["challenge"]
        expected = base64.urlsafe_b64decode(
            encoded_challenge + "=" * (-len(encoded_challenge) % 4)
        )
        verified = verify(
            credential=json.dumps(credential),
            expected_challenge=expected,
            expected_rp_id=settings.WEBAUTHN_RP_ID,
            expected_origin=[settings.WEBAUTHN_ORIGIN, *_android_passkey_origins()],
            credential_public_key=passkey.public_key,
            credential_current_sign_count=passkey.sign_count,
            require_user_verification=True,
        )
        passkey.sign_count = verified.new_sign_count
        passkey.save(update_fields=["sign_count"])
        backend = (
            getattr(settings, "AUTHENTICATION_BACKENDS", None)
            or ["django.contrib.auth.backends.ModelBackend"]
        )[0]
        login(request, passkey.user, backend=backend)
        request.session.save()
        request.session["passkey_authenticated"] = True
        request.session["authenticated_via"] = "passkey"
        request.session.modified = True
        request.session.save()
        pocket = _pocket_user(request)
        return JsonResponse({
            "ok": True,
            "authenticated": True,
            "authenticationMethod": "passkey",
            "user": {
                "username": passkey.user.username,
                "isStaff": passkey.user.is_staff,
                "name": pocket.name if pocket else passkey.user.username,
            },
        })
    except Exception as exc:
        logger.info("Passkey sign-in rejected: %s", exc)
        return JsonResponse({"error": "Could not verify the passkey. Try again."}, status=400)


@api_login_required
@require_POST
def passkey_register(request):
    library = _webauthn()
    if library is None:
        return JsonResponse({"error": "Passkey support is not installed on the server."}, status=503)
    try:
        body = json.loads(request.body or b"{}")
        credential = body["credential"]
        if isinstance(credential, str):
            credential = json.loads(credential)
        challenge_record = PasskeyRegistrationChallenge.objects.filter(user=request.user).first()
        if challenge_record is None or challenge_record.expires_at <= timezone.now():
            return JsonResponse({"error": "Registration expired. Start again."}, status=400)
        verify = library[2]
        expected = base64.urlsafe_b64decode(challenge_record.challenge + "=" * (-len(challenge_record.challenge) % 4))
        expected_origins = [settings.WEBAUTHN_ORIGIN, *_android_passkey_origins()]
        verified = verify(
            credential=json.dumps(credential),
            expected_challenge=expected,
            expected_rp_id=settings.WEBAUTHN_RP_ID,
            expected_origin=expected_origins,
            require_user_verification=True,
        )
        raw_id = verified.credential_id
        credential_id = base64.urlsafe_b64encode(raw_id).decode().rstrip("=")
        PasskeyCredential.objects.update_or_create(
            credential_id=credential_id,
            defaults={
                "user": request.user,
                "public_key": verified.credential_public_key,
                "sign_count": verified.sign_count,
                "name": str(body.get("name", "Android passkey"))[:100],
                "transports": body.get("transports", []),
            },
        )
        challenge_record.delete()
        return JsonResponse({"ok": True})
    except Exception as exc:
        logger.info("Passkey registration rejected: %s", exc)
        return JsonResponse({"error": "Could not verify the passkey. Try again."}, status=400)


@api_login_required
@require_GET
def passkeys(request):
    return JsonResponse({"passkeys": [
        {"id": item.pk, "createdAt": item.created_at.isoformat()}
        for item in PasskeyCredential.objects.filter(user=request.user)
    ]})


@api_login_required
@require_POST
def passkey_delete(request, credential_pk):
    deleted, _ = PasskeyCredential.objects.filter(user=request.user, pk=credential_pk).delete()
    if not deleted:
        return JsonResponse({"error": "Passkey not found."}, status=404)
    return JsonResponse({"ok": True})


def _pocket_user(request):
    pocket = PocketUser.objects.filter(auth_user=request.user).first()
    if pocket is None:
        pocket = PocketUser.objects.filter(email=request.user.email).first()
    return pocket


def _errors(form):
    return {
        field: [item["message"] for item in errors]
        for field, errors in form.errors.get_json_data().items()
    }


def _json_report(report):
    data = asdict(report) if is_dataclass(report) else report
    return data


@ensure_csrf_cookie
@require_GET
def csrf(request):
    return JsonResponse({"csrfToken": get_token(request)})


@require_POST
def login_api(request):
    username = request.POST.get("username", "").strip()
    password = request.POST.get("password", "")
    user = authenticate(request, username=username, password=password)
    if user is None or not user.is_active:
        return JsonResponse({"error": "Invalid username or password."}, status=400)
    login(request, user)
    pocket = _pocket_user(request)
    return JsonResponse({
        "ok": True,
        "user": {
            "username": user.username,
            "isStaff": user.is_staff,
            "name": pocket.name if pocket else user.username,
        },
    })


@require_POST
def register_api(request):
    form = UserRegistrationForm(request.POST)
    if not form.is_valid():
        return JsonResponse({"errors": _errors(form)}, status=400)
    user = form.save()
    login(request, user)
    pocket = _pocket_user(request)
    return JsonResponse({
        "ok": True,
        "user": {
            "username": user.username,
            "isStaff": user.is_staff,
            "name": pocket.name if pocket else user.username,
        },
    })


@api_login_required
@require_POST
def logout_api(request):
    logout(request)
    return JsonResponse({"ok": True})


@api_login_required
@require_GET
def me(request):
    pocket = _pocket_user(request)
    return JsonResponse({
        "username": request.user.username,
        "isStaff": request.user.is_staff,
        "name": pocket.name if pocket else request.user.username,
    })


@api_login_required
@require_POST
def push_register(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    token = request.POST.get("token", "").strip()
    if not token:
        return JsonResponse({"error": "Push token is required."}, status=400)

    platform = request.POST.get("platform", "").strip()[:20]
    device, created = PushDevice.objects.update_or_create(
        token=token,
        defaults={"user": pocket, "platform": platform, "is_active": True},
    )
    if not created:
        device.save(update_fields=["user", "platform", "is_active", "updated_at"])
    return JsonResponse({"ok": True})


@api_login_required
@require_POST
def push_unregister(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)
    token = request.POST.get("token", "").strip()
    if not token:
        return JsonResponse({"error": "Push token is required."}, status=400)
    PushDevice.objects.filter(user=pocket, token=token).update(is_active=False)
    return JsonResponse({"ok": True})


@api_login_required
@require_POST
def password_action(request):
    form = PasswordChangeForm(user=request.user, data=request.POST)
    if not form.is_valid():
        return JsonResponse({"errors": _errors(form)}, status=400)
    form.save()
    return JsonResponse({"ok": True})


@api_login_required
@require_GET
def dashboard(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    balances = [
        {"id": item.pk, "name": item.name}
        for item in pocket.balances.all()
    ]
    budget_months = list(
        BudgetMonth.objects.filter(user=pocket)
        .select_related("balance")
        .order_by("-year", "-month", "-id")
    )
    expense_totals = {
        row["budget_month_id"]: row["total"] or 0
        for row in DailyExpense.objects.filter(
            budget_month__user=pocket
        )
        .values("budget_month_id")
        .annotate(total=Sum(Abs(F("amount"))))
    }
    months = []
    for month in budget_months:
        months.append({
            "id": month.pk,
            "name": month.name,
            "year": month.year,
            "month": month.month,
            "monthLabel": month.month_label,
            "balance": month.balance.name if month.balance else None,
            "balanceId": month.balance_id,
            "category": month.category,
            "totalMoney": str(month.total_money),
            # The dashboard only needs the combined spending total. Generate
            # the full report lazily on the Main Balance detail/report screen.
            "report": {"total_actual_spent": str(expense_totals.get(month.pk, 0))},
        })
    return JsonResponse({
        "user": {
            "name": pocket.name,
            "email": pocket.email,
            "username": request.user.username,
            "aiLearningEnabled": pocket.ai_learning_enabled,
        },
        "balances": balances,
        "months": months,
    })


@api_login_required
@require_GET
def how_much(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)
    if request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)

    months = BudgetMonth.objects.filter(user=pocket).select_related("balance")
    year_value, month_value = request.GET.get("year"), request.GET.get("month")
    if year_value is None or month_value is None:
        latest = months.order_by("-year", "-month", "-created_at", "-id").first()
        if latest is None:
            return JsonResponse({
                "groups": [], "totals": {}, "tabs": {},
                "budgetReviewRows": [], "actualReviewRows": [],
                "groupChoices": [], "balances": [], "aiLearningEnabled": pocket.ai_learning_enabled,
            })
        year, month_num = latest.year, latest.month
    else:
        try:
            year, month_num = int(year_value), int(month_value)
        except (TypeError, ValueError):
            return JsonResponse({"error": "A valid year and month are required."}, status=400)
        if year < 1 or not 1 <= month_num <= 12:
            return JsonResponse({"error": "A valid year and month are required."}, status=400)

    month_options = months.filter(year=year, month=month_num).order_by("name", "id")
    balance_id = request.GET.get("main_balance_id", "all")
    if balance_id != "all":
        try:
            balance_pk = int(balance_id)
        except ValueError:
            return JsonResponse({"error": "Invalid Main Balance identifier."}, status=400)
        selected = month_options.filter(pk=balance_pk).first()
        if selected is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        selected_months = [selected]
    else:
        selected_months = list(month_options)

    result = build_how_much_analysis(pocket, selected_months)
    result.update({
        "year": year,
        "month": month_num,
        "monthLabel": f"{settings.MONTH_NAMES[month_num]} {year}",
        "selectedBalanceId": balance_id,
        "balances": [
            {"id": item.pk, "name": item.name or item.month_label}
            for item in month_options
        ],
        "aiLearningEnabled": pocket.ai_learning_enabled,
    })
    return JsonResponse(result)


@api_login_required
@require_POST
def category_group_review_action(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)
    if request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)
    category_name = request.POST.get("category_name", "").strip()[:100]
    side = request.POST.get("side", "")
    decision = request.POST.get("decision", "")
    group_name = request.POST.get("group_name", "").strip()[:100]
    feedback_text = request.POST.get("feedback_text", "").strip()[:255]
    if decision == "manual":
        group_name = (request.POST.get("manual_group") or group_name).strip()[:100]
    if (
        not category_name
        or side not in {"budget", "actual"}
        or decision not in {"approved", "rejected", "manual"}
        or (decision != "rejected" and not group_name)
    ):
        return JsonResponse({"error": "Choose a valid category review and group."}, status=400)

    review = CategoryGroupReview.objects.filter(
        user=pocket, side=side, category_name__iexact=category_name
    ).first()
    if review is None:
        review = CategoryGroupReview(user=pocket, side=side, category_name=category_name)
    review.decision = decision
    review.group_name = group_name if decision != "rejected" else ""
    review.feedback_text = feedback_text
    review.save()

    if decision in {"approved", "manual"} and pocket.ai_learning_enabled:
        CategoryGroupFeedback.objects.filter(
            user=pocket, side=side, category_name__iexact=category_name
        ).delete()
        CategoryGroupFeedback.objects.create(
            user=pocket,
            side=side,
            category_name=category_name,
            group_name=review.group_name,
            confirmed_text=feedback_text,
        )
    return JsonResponse({"ok": True, "review": {
        "categoryName": review.category_name,
        "side": review.side,
        "decision": review.decision,
        "groupName": review.group_name,
        "feedbackText": review.feedback_text,
    }})


@api_login_required
@require_POST
def ai_learning_action(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)
    if request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)
    enabled = request.POST.get("enabled", "").strip().lower()
    if enabled not in {"true", "false", "1", "0", "on", "off"}:
        return JsonResponse({"error": "Choose whether AI learning is enabled."}, status=400)
    pocket.ai_learning_enabled = enabled in {"true", "1", "on"}
    pocket.save(update_fields=["ai_learning_enabled"])
    return JsonResponse({"ok": True, "aiLearningEnabled": pocket.ai_learning_enabled})


@api_login_required
@require_POST
def dashboard_action(request):
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    action = request.POST.get("action")
    if action == "create_balance":
        form = BalanceForm(request.POST)
        if form.is_valid():
            balance = form.save(commit=False)
            balance.user = pocket
            balance.save()
            return JsonResponse({"ok": True, "id": balance.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "create_budget":
        data = request.POST.copy()
        if "total_money" in data and isinstance(data["total_money"], str):
            data["total_money"] = data["total_money"].replace(",", "").strip()
        if "year" in data and isinstance(data["year"], str):
            data["year"] = data["year"].strip()
        if "month" in data and isinstance(data["month"], str):
            raw_month = data["month"].strip()
            if raw_month and not raw_month.isdigit():
                for idx, mname in enumerate(settings.MONTH_NAMES):
                    if idx > 0 and mname.lower().startswith(raw_month.lower()):
                        raw_month = str(idx)
                        break
            data["month"] = raw_month
        if not data.get("balance"):
            default_balance = pocket.balances.first()
            if default_balance is None:
                default_balance = Balance.objects.create(user=pocket, name="Main Wallet")
            data["balance"] = str(default_balance.pk)
        if not data.get("category") or not str(data.get("category")).strip():
            data["category"] = "General"
        form = BudgetMonthForm(data, balance_qs=pocket.balances.all())
        if form.is_valid():
            month = form.save(commit=False)
            month.user = pocket
            month.save()
            return JsonResponse({"ok": True, "id": month.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "edit_budget_month":
        month = BudgetMonth.objects.filter(
            pk=request.POST.get("budget_month_id"),
            user=pocket,
        ).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = MainBalanceUpdateForm(request.POST, instance=month)
        form.fields["balance"].queryset = pocket.balances.all()
        if form.is_valid():
            form.save()
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "delete_budget_month":
        month = BudgetMonth.objects.filter(
            pk=request.POST.get("budget_month_id"),
            user=pocket,
        ).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        month.delete()
        return JsonResponse({"ok": True})

    if action == "delete_balance":
        balance = Balance.objects.filter(
            pk=request.POST.get("balance_id"),
            user=pocket,
        ).first()
        if balance is None:
            return JsonResponse({"error": "Wallet group not found."}, status=404)
        if balance.months.exists():
            return JsonResponse(
                {"error": "Delete the Main Balances in this wallet group first."},
                status=400,
            )
        balance.delete()
        return JsonResponse({"ok": True})

    if action == "add_money_entry":
        month = BudgetMonth.objects.filter(pk=request.POST.get("budget_month"), user=pocket).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = InputBalanceForm(request.POST)
        if form.is_valid():
            entry = form.save(commit=False)
            entry.budget_month = month
            entry.save()
            return JsonResponse({"ok": True, "id": entry.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action in ("add_expense", "add_transaction"):
        month = BudgetMonth.objects.filter(pk=request.POST.get("budget_month"), user=pocket).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = DailyExpenseForm(
            request.POST,
            month_qs=BudgetMonth.objects.filter(pk=month.pk),
            category_qs=month.categories.all(),
            sub_balance_qs=month.sub_balances.all(),
            sub_balance_required=request.POST.get("expense_type") == "sub",
        )
        if form.is_valid():
            expense = form.save(commit=False)
            expense.budget_month = month
            expense.save()
            if expense.category_id:
                try:
                    send_category_report_email(expense.category)
                except Exception:
                    logger.exception("Failed to send category report from mobile API.")
            return JsonResponse({"ok": True, "id": expense.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "create_expense_category":
        month = BudgetMonth.objects.filter(pk=request.POST.get("budget_month"), user=pocket).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        name = request.POST.get("name", "").strip()
        if not name:
            return JsonResponse({"error": "Category name is required."}, status=400)
        sub = None
        if request.POST.get("category_type") == "sub":
            sub = month.sub_balances.filter(pk=request.POST.get("sub_balance")).first()
            if sub is None:
                return JsonResponse({"error": "Sub-Balance not found."}, status=404)
        if BudgetCategory.objects.filter(
            budget_month=month,
            sub_balance=sub,
            name=name,
        ).exists():
            return JsonResponse({"error": "A category with this name already exists."}, status=400)
        category = BudgetCategory.objects.create(
            budget_month=month,
            sub_balance=sub,
            name=name,
            estimated_amount=0,
        )
        return JsonResponse({"ok": True, "id": category.pk})

    if action == "update_expense":
        expense = DailyExpense.objects.filter(
            pk=request.POST.get("expense_id"),
            budget_month__user=pocket,
        ).first()
        if expense is None:
            return JsonResponse({"error": "Expense not found."}, status=404)
        form = DailyExpenseForm(
            request.POST,
            instance=expense,
            month_qs=BudgetMonth.objects.filter(pk=expense.budget_month_id),
            category_qs=BudgetCategory.objects.filter(
                budget_month=expense.budget_month,
                sub_balance=expense.sub_balance,
            ),
            sub_balance_qs=expense.budget_month.sub_balances.all(),
            sub_balance_required=expense.sub_balance_id is not None,
        )
        if form.is_valid():
            updated = form.save()
            try:
                send_category_report_email(updated.category)
            except Exception:
                logger.exception("Failed to send category report from mobile API.")
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "delete_expense":
        expense = DailyExpense.objects.filter(
            pk=request.POST.get("expense_id"),
            budget_month__user=pocket,
        ).first()
        if expense is None:
            return JsonResponse({"error": "Expense not found."}, status=404)
        delete_profile = str(request.POST.get("delete_profile") or "").strip().lower() in (
            "1", "true", "yes"
        )
        linked_logs = GuestImportLog.objects.filter(
            user=pocket, daily_expense_id=expense.pk
        )
        linked_profile_uuids = list(
            linked_logs.values_list("profile_uuid", flat=True).distinct()
        )
        if delete_profile and linked_profile_uuids:
            from budget.models import GuestProfile

            all_logs = GuestImportLog.objects.filter(profile_uuid__in=linked_profile_uuids)
            other_expense_ids = list(
                all_logs.exclude(daily_expense_id__isnull=True).values_list(
                    "daily_expense_id", flat=True
                )
            )
            if other_expense_ids:
                DailyExpense.objects.filter(pk__in=other_expense_ids).delete()
            all_logs.delete()
            GuestProfile.objects.filter(uuid__in=linked_profile_uuids).delete()
        else:
            linked_logs.delete()
            expense.delete()
        return JsonResponse({"ok": True, "deletedProfileUuids": linked_profile_uuids if delete_profile else []})

    if action == "finish_month":
        month = BudgetMonth.objects.filter(
            pk=request.POST.get("budget_month_id"),
            user=pocket,
        ).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        report = generate_monthly_report(month.pk, aggregate_same_month=False)
        sent = send_monthly_report_email(pocket.email, pocket.name, report)
        return JsonResponse({"ok": sent})

    if action == "add_extra_money":
        month = BudgetMonth.objects.filter(
            pk=request.POST.get("budget_month"),
            user=pocket,
        ).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = UnexpectedMoneyForm(
            request.POST,
            month_qs=BudgetMonth.objects.filter(pk=month.pk),
            category_qs=month.categories.filter(sub_balance__isnull=True),
        )
        if form.is_valid():
            entry = form.save(commit=False)
            entry.budget_month = month
            entry.save()
            return JsonResponse({"ok": True, "id": entry.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "save_custom_category_budget":
        month = BudgetMonth.objects.filter(pk=request.POST.get("budget_month"), user=pocket).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = CustomCategoryBudgetForm(
            request.POST,
            month_qs=BudgetMonth.objects.filter(pk=month.pk),
            category_qs=month.categories.all(),
        )
        if form.is_valid():
            form.save()
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "update_category_budget":
        category = BudgetCategory.objects.filter(
            pk=request.POST.get("category_id"),
            budget_month__user=pocket,
        ).first()
        if category is None:
            return JsonResponse({"error": "Category not found."}, status=404)
        form = CategoryBudgetUpdateForm(request.POST)
        if form.is_valid():
            category.estimated_amount = form.cleaned_data["estimated_amount"]
            category.save(update_fields=["estimated_amount"])
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "save_period_budget":
        month = BudgetMonth.objects.filter(
            pk=request.POST.get("budget_month"),
            user=pocket,
        ).first()
        if month is None:
            return JsonResponse({"error": "Main Balance not found."}, status=404)
        form = PeriodBudgetForm(request.POST, month_qs=BudgetMonth.objects.filter(pk=month.pk))
        if form.is_valid():
            form.save()
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)

    if action == "delete_category_budget":
        category = BudgetCategory.objects.filter(
            pk=request.POST.get("category_id"),
            budget_month__user=pocket,
        ).first()
        if category is None:
            return JsonResponse({"error": "Category not found."}, status=404)
        if category.expenses.exists():
            return JsonResponse(
                {"error": "A category with expense history cannot be deleted."},
                status=400,
            )
        category.delete()
        return JsonResponse({"ok": True})

    return JsonResponse({"error": "Unsupported dashboard action."}, status=400)


@api_login_required
@require_GET
def month_detail(request, month_id):
    pocket = _pocket_user(request)
    month = BudgetMonth.objects.filter(pk=month_id, user=pocket).select_related("balance").first()
    if month is None:
        return JsonResponse({"error": "Main Balance not found."}, status=404)

    report = generate_monthly_report(month.pk, aggregate_same_month=False)
    categories = [
        {
            "id": item.pk,
            "name": item.name,
            "estimated_amount": str(item.estimated_amount),
            "period_index": item.period_index,
            "sub_balance_id": item.sub_balance_id,
        }
        for item in month.categories.all()
    ]
    subs = [
        {
            "id": item.pk,
            "name": item.name,
            "allocationMode": item.allocation_mode,
            "sourceInputBalanceId": item.source_input_balance_id,
            "balance_amount": str(item.balance_amount),
            "balance_date": item.balance_date.isoformat() if item.balance_date else None,
            "allocatedAmount": str(item.allocated_amount),
            "totalActualSpent": str(item.total_actual_spent),
            "remainingBalance": str(item.remaining_balance),
        }
        for item in month.sub_balances.all()
    ]
    imported_profile_by_expense = {
        row["daily_expense_id"]: row["profile_uuid"]
        for row in GuestImportLog.objects.filter(
            user=month.user,
            budget_month=month,
            daily_expense_id__isnull=False,
        ).values("daily_expense_id", "profile_uuid")
    }
    imported_profile_names = {}
    if imported_profile_by_expense:
        from budget.models import GuestProfile

        imported_profile_names = dict(
            GuestProfile.objects.filter(
                uuid__in=imported_profile_by_expense.values()
            ).values_list("uuid", "name")
        )
    expenses = [
        {
            "id": item.pk,
            "category__name": item.category.name,
            "category_id": item.category_id,
            "sub_balance_id": item.sub_balance_id,
            "expense_date": item.expense_date.isoformat(),
            "amount": str(item.amount),
            "note": item.note,
            "source_profile_uuid": imported_profile_by_expense.get(item.pk),
            "quick_tracker_profile_name": (
                imported_profile_names.get(imported_profile_by_expense[item.pk], item.note)
                if item.pk in imported_profile_by_expense
                else None
            ),
        }
        for item in month.expenses.select_related("category").order_by("-expense_date", "-id")
    ]
    input_entries = [
        {
            "id": item.pk,
            "category": item.category,
            "amount": str(item.amount),
            "note": item.note,
            "created_at": item.created_at.isoformat(),
        }
        for item in month.input_balances.all()
    ]
    return JsonResponse({
        "id": month.pk,
        "name": month.name,
        "year": month.year,
        "month": month.month,
        "monthLabel": month.month_label,
        "balance": month.balance.name if month.balance else None,
        "totalMoney": str(month.total_money),
        "inputBalances": input_entries,
        "subBalances": subs,
        "categories": categories,
        "expenses": expenses,
        "report": _json_report(report),
    })


@api_login_required
@require_POST
def main_balance_action(request, month_id):
    pocket = _pocket_user(request)
    month = BudgetMonth.objects.filter(pk=month_id, user=pocket).first()
    if month is None:
        return JsonResponse({"error": "Main Balance not found."}, status=404)

    action = request.POST.get("action")
    if action == "edit":
        form = MainBalanceUpdateForm(request.POST, instance=month)
        form.fields["balance"].queryset = pocket.balances.all()
        if form.is_valid():
            form.save()
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "create_sub_balance":
        form = SubBalanceForm(
            request.POST,
            parent_month=month,
            month_qs=BudgetMonth.objects.filter(pk=month.pk),
            input_balance_qs=month.input_balances.all(),
        )
        if form.is_valid():
            sub = form.save(commit=False)
            sub.budget_month = month
            sub.save()
            return JsonResponse({"ok": True, "id": sub.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "delete":
        month.delete()
        return JsonResponse({"ok": True})
    return JsonResponse({"error": "Unsupported Main Balance action."}, status=400)


@api_login_required
@require_GET
def sub_balance_detail(request, sub_balance_id):
    pocket = _pocket_user(request)
    sub = SubBalance.objects.filter(pk=sub_balance_id, budget_month__user=pocket).select_related("budget_month").first()
    if sub is None:
        return JsonResponse({"error": "Sub Balance not found."}, status=404)
    categories = [
        {"id": item.pk, "name": item.name, "estimated_amount": str(item.estimated_amount)}
        for item in sub.categories.all()
    ]
    expenses = [
        {"id": item.pk, "category_id": item.category_id, "category__name": item.category.name, "expense_date": item.expense_date.isoformat(), "amount": str(item.amount), "note": item.note}
        for item in sub.expenses.select_related("category").order_by("-expense_date", "-id")
    ]
    return JsonResponse({
        "id": sub.pk,
        "name": sub.name,
        "monthLabel": sub.budget_month.month_label,
        "budgetMonthId": sub.budget_month_id,
        "year": sub.budget_month.year,
        "month": sub.budget_month.month,
        "allocationMode": sub.allocation_mode,
        "sourceInputBalanceId": sub.source_input_balance_id,
        "balance_amount": str(sub.balance_amount),
        "balanceAmount": str(sub.balance_amount),
        "balanceDate": sub.balance_date.isoformat() if sub.balance_date else "",
        "allocatedAmount": str(sub.allocated_amount),
        "totalActualSpent": str(sub.total_actual_spent),
        "remainingBalance": str(sub.remaining_balance),
        "categories": categories,
        "expenses": expenses,
    })


@api_login_required
@require_POST
def sub_balance_action(request, sub_balance_id):
    pocket = _pocket_user(request)
    sub = SubBalance.objects.filter(
        pk=sub_balance_id,
        budget_month__user=pocket,
    ).first()
    if sub is None:
        return JsonResponse({"error": "Sub Balance not found."}, status=404)
    action = request.POST.get("action")
    if action == "edit":
        form = SubBalanceForm(
            request.POST,
            instance=sub,
            parent_month=sub.budget_month,
            month_qs=BudgetMonth.objects.filter(pk=sub.budget_month_id),
            input_balance_qs=sub.budget_month.input_balances.all(),
        )
        if form.is_valid():
            form.save()
            return JsonResponse({"ok": True})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "add_category":
        form = SubBalanceCategoryForm(request.POST, sub_balance=sub)
        if form.is_valid():
            category = form.save()
            return JsonResponse({"ok": True, "id": category.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "delete_category":
        category = sub.categories.filter(pk=request.POST.get("category_id")).first()
        if category is None:
            return JsonResponse({"error": "Category not found."}, status=404)
        if category.expenses.exists():
            return JsonResponse({"error": "A category used by an existing transaction cannot be deleted."}, status=400)
        category.delete()
        return JsonResponse({"ok": True})
    if action == "add_transaction":
        form = SubBalanceTransactionForm(request.POST, sub_balance=sub)
        if form.is_valid():
            expense = form.save()
            try:
                send_category_report_email(expense.category)
            except Exception:
                logger.exception("Failed to send Sub-Balance category report.")
            return JsonResponse({"ok": True, "id": expense.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "update_transaction":
        expense = sub.expenses.filter(pk=request.POST.get("transaction_id")).first()
        if expense is None:
            return JsonResponse({"error": "Transaction not found."}, status=404)
        form = SubBalanceTransactionForm(
            request.POST,
            instance=expense,
            sub_balance=sub,
        )
        if form.is_valid():
            expense = form.save()
            try:
                send_category_report_email(expense.category)
            except Exception:
                logger.exception("Failed to send updated Sub-Balance category report.")
            return JsonResponse({"ok": True, "id": expense.pk})
        return JsonResponse({"errors": _errors(form)}, status=400)
    if action == "delete_transaction":
        expense = sub.expenses.filter(pk=request.POST.get("transaction_id")).first()
        if expense is None:
            return JsonResponse({"error": "Transaction not found."}, status=404)
        expense.delete()
        return JsonResponse({"ok": True})
    if action == "finish":
        sent = send_sub_balance_report_email(sub)
        return JsonResponse({"ok": sent})
    if action == "delete":
        sub.delete()
        return JsonResponse({"ok": True})
    return JsonResponse({"error": "Unsupported Sub Balance action."}, status=400)


@api_login_required
@require_GET
def report(request, month_id):
    pocket = _pocket_user(request)
    month = BudgetMonth.objects.filter(pk=month_id, user=pocket).first()
    if month is None:
        return JsonResponse({"error": "Main Balance not found."}, status=404)
    return JsonResponse(_json_report(generate_monthly_report(month.pk, aggregate_same_month=False)))


@api_login_required
@require_POST
def report_action(request, month_id):
    pocket = _pocket_user(request)
    month = BudgetMonth.objects.filter(pk=month_id, user=pocket).first()
    if month is None:
        return JsonResponse({"error": "Main Balance not found."}, status=404)
    if request.POST.get("action") != "email":
        return JsonResponse({"error": "Unsupported report action."}, status=400)
    report_data = generate_monthly_report(month.pk, aggregate_same_month=False)
    sent = send_monthly_report_email(pocket.email, pocket.name, report_data)
    return JsonResponse(
        {"ok": sent, "report": _json_report(report_data)}
    )


@api_login_required
@require_GET
def admin_dashboard(request):
    if not request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)
    return JsonResponse({
        "total_users": PocketUser.objects.count(),
        "total_months": BudgetMonth.objects.count(),
        "total_expenses": DailyExpense.objects.count(),
        "total_allocated": str(sum((item.allocated_amount for item in SubBalance.objects.all()), 0)),
        "total_spent": str(sum((item.total_actual_spent for item in SubBalance.objects.all()), 0)),
    })


@api_login_required
@require_GET
def admin_users(request):
    if not request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)
    users = []
    for pocket in PocketUser.objects.select_related("auth_user").all():
        users.append({
            "id": pocket.pk,
            "name": pocket.name,
            "email": pocket.email,
            "username": pocket.auth_user.username if pocket.auth_user else "",
            "isActive": pocket.auth_user.is_active if pocket.auth_user else False,
            "monthCount": pocket.months.count(),
        })
    return JsonResponse({"users": users})


@api_login_required
@require_POST
def admin_users_action(request):
    if not request.user.is_staff:
        return JsonResponse({"error": "Administrator access required."}, status=403)
    action = request.POST.get("action")
    user_id = request.POST.get("user_id")
    pocket = PocketUser.objects.filter(pk=user_id).select_related("auth_user").first()
    if pocket is None:
        return JsonResponse({"error": "User not found."}, status=404)
    if action == "toggle_active" and pocket.auth_user:
        pocket.auth_user.is_active = not pocket.auth_user.is_active
        pocket.auth_user.save(update_fields=["is_active"])
    elif action == "delete_user":
        auth_user = pocket.auth_user
        pocket.delete()
        if auth_user:
            auth_user.delete()
    else:
        return JsonResponse({"error": "Unsupported admin action."}, status=400)
    return JsonResponse({"ok": True})
