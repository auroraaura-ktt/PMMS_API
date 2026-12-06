from dataclasses import asdict, is_dataclass
from functools import wraps
import hmac
import json
import logging
import os

from django.contrib.auth import authenticate, login, logout
from django.contrib.auth.forms import PasswordChangeForm
from django.contrib.auth.models import User
from django.core.mail import EmailMessage
from django.db.models import F, Sum
from django.http import HttpResponseNotAllowed, JsonResponse
from django.middleware.csrf import get_token
from django.views.decorators.csrf import ensure_csrf_cookie
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_POST
from django.db.models.functions import Abs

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
    DailyExpense,
    InputBalance,
    PocketUser,
    PushDevice,
    SubBalance,
)
from budget.services.report_service import generate_monthly_report
from budget.services.automated_email_service import send_category_report_email
from budget.services.email_service import (
    send_monthly_report_email,
    send_sub_balance_report_email,
)

logger = logging.getLogger(__name__)


def api_login_required(view):
    @wraps(view)
    def wrapped(request, *args, **kwargs):
        if not request.user.is_authenticated:
            return JsonResponse({"error": "Authentication required."}, status=401)
        return view(request, *args, **kwargs)
    return wrapped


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


@csrf_exempt
@require_POST
def push_test(request):
    """Send a single diagnostic FCM message using server-side credentials."""
    expected_secret = os.getenv("PUSH_TEST_SECRET", "")
    supplied_secret = request.headers.get("X-Push-Test-Secret", "")
    if not expected_secret or not hmac.compare_digest(supplied_secret, expected_secret):
        return JsonResponse({"error": "Unauthorized."}, status=401)

    try:
        payload = json.loads(request.body or b"{}")
    except (json.JSONDecodeError, UnicodeDecodeError):
        return JsonResponse({"error": "Request body must be valid JSON."}, status=400)
    token = payload.get("token", "").strip() if isinstance(payload, dict) else ""
    if not token:
        return JsonResponse({"error": "FCM token is required."}, status=400)

    try:
        from firebase_admin import messaging
        from budget.services.push_service import _firebase_app

        app = _firebase_app()
        if app is None:
            return JsonResponse({"error": "Firebase credentials are not configured."}, status=503)
        message = messaging.Message(
            notification=messaging.Notification(
                title="PMMS Test",
                body="Firebase Admin SDK is working!",
            ),
            token=token,
        )
        response = messaging.send(message, app=app)
    except Exception:
        logger.exception("FCM diagnostic notification failed.")
        return JsonResponse({"error": "Firebase could not send the notification."}, status=502)

    return JsonResponse({"ok": True, "messageId": response})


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
        "user": {"name": pocket.name, "email": pocket.email, "username": request.user.username},
        "balances": balances,
        "months": months,
    })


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
        form = BudgetMonthForm(request.POST)
        form.fields["balance"].queryset = pocket.balances.all()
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
        expense.delete()
        return JsonResponse({"ok": True})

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
    expenses = [
        {
            "id": item.pk,
            "category__name": item.category.name,
            "category_id": item.category_id,
            "sub_balance_id": item.sub_balance_id,
            "expense_date": item.expense_date.isoformat(),
            "amount": str(item.amount),
            "note": item.note,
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
