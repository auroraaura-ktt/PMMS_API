"""API endpoints for Quick Offline Money Tracker (guest sync & account import)."""

from __future__ import annotations

import hashlib
import hmac
import json
import re
import secrets
from datetime import date, datetime
from calendar import monthrange
from decimal import Decimal

from django.db import transaction
from django.http import JsonResponse
from django.utils import timezone
from django.utils.dateparse import parse_date, parse_datetime
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_POST

from budget.api import _pocket_user, api_login_required
from budget.models import (
    BudgetCategory,
    BudgetMonth,
    DailyExpense,
    GuestImportLog,
    GuestInstallation,
    GuestProfile,
    GuestTransaction,
)

_SAFE_UUID_RE = re.compile(r"^[A-Za-z0-9._-]{8,64}$")
_QUICK_TRACKER_CATEGORY = "Offline Tracker"


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _parse_json_body(request):
    try:
        raw = request.body.decode("utf-8") if request.body else "{}"
        data = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None, JsonResponse({"error": "Invalid JSON payload."}, status=400)
    if not isinstance(data, dict):
        return None, JsonResponse({"error": "JSON body must be an object."}, status=400)
    return data, None


def _valid_uuid(value) -> str | None:
    if not isinstance(value, str):
        return None
    cleaned = value.strip()
    if not _SAFE_UUID_RE.match(cleaned):
        return None
    return cleaned


def _parse_iso_datetime(value, *, default_now: bool = False) -> datetime | None:
    if value is None or value == "":
        return timezone.now() if default_now else None
    if not isinstance(value, str):
        return None
    parsed = parse_datetime(value.strip())
    if parsed is None:
        parsed_day = parse_date(value.strip())
        if parsed_day is None:
            return None
        parsed = datetime(parsed_day.year, parsed_day.month, parsed_day.day)
    if timezone.is_naive(parsed):
        parsed = timezone.make_aware(parsed, timezone.utc)
    return parsed


def _parse_iso_date(value) -> date | None:
    if not isinstance(value, str):
        return None
    return parse_date(value.strip()[:10])


def _parse_int(value, *, default=None) -> int | None:
    if value is None or value == "":
        return default
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, str):
        try:
            return int(value.strip())
        except ValueError:
            return None
    return None


def _parse_sync_period(value) -> int:
    period = _parse_int(value, default=5)
    if period not in (1, 2, 3, 4, 5):
        return 5
    return period


def _authenticate_guest(request, data: dict | None = None):
    installation_uuid = _valid_uuid(
        request.headers.get("X-Guest-Installation")
        or (data.get("installationUuid") if data else None)
    )
    guest_token = (
        request.headers.get("X-Guest-Token")
        or (data.get("guestToken") if data else None)
        or ""
    ).strip()
    if not installation_uuid or not guest_token:
        return None, JsonResponse(
            {"error": "Guest installation credentials are required."},
            status=401,
        )

    installation = GuestInstallation.objects.filter(
        installation_uuid=installation_uuid
    ).first()
    if installation is None:
        return None, JsonResponse(
            {"error": "Guest installation is not registered."},
            status=401,
        )
    if not hmac.compare_digest(installation.token_hash, _hash_token(guest_token)):
        return None, JsonResponse(
            {"error": "Invalid guest token."},
            status=403,
        )

    installation.save(update_fields=["last_seen_at"])
    return installation, None


def _serialize_profile(profile: GuestProfile) -> dict:
    return {
        "uuid": profile.uuid,
        "name": profile.name,
        "openingBalance": profile.opening_balance,
        "syncPeriodDays": profile.sync_period_days,
        "mainBalanceId": profile.imported_budget_month_id,
        "createdAt": profile.client_created_at.isoformat(),
        "updatedAt": profile.client_updated_at.isoformat(),
        "deletedAt": profile.deleted_at.isoformat() if profile.deleted_at else None,
        "importedAt": profile.imported_at.isoformat() if profile.imported_at else None,
    }


def _serialize_transaction(tx: GuestTransaction) -> dict:
    return {
        "uuid": tx.uuid,
        "profileUuid": tx.profile.uuid,
        "type": tx.transaction_type,
        "amount": tx.amount,
        "note": tx.note,
        "transactionDate": tx.transaction_date.isoformat(),
        "createdAt": tx.client_created_at.isoformat(),
        "updatedAt": tx.client_updated_at.isoformat(),
        "deletedAt": tx.deleted_at.isoformat() if tx.deleted_at else None,
    }


@csrf_exempt
@require_POST
def guest_register(request):
    """Register a stable anonymous guest installation and return its token."""
    data, error = _parse_json_body(request)
    if error is not None:
        return error

    installation_uuid = _valid_uuid(
        data.get("installationUuid") or request.headers.get("X-Guest-Installation")
    )
    if not installation_uuid:
        return JsonResponse(
            {"error": "A valid installationUuid is required."},
            status=400,
        )

    existing = GuestInstallation.objects.filter(
        installation_uuid=installation_uuid
    ).first()
    if existing is not None:
        presented_token = (
            request.headers.get("X-Guest-Token")
            or str(data.get("guestToken") or "")
        ).strip()
        if not presented_token or not hmac.compare_digest(
            existing.token_hash, _hash_token(presented_token)
        ):
            return JsonResponse(
                {"error": "Installation UUID is already registered."},
                status=403,
            )
        existing.save(update_fields=["last_seen_at"])
        return JsonResponse(
            {
                "ok": True,
                "installationUuid": existing.installation_uuid,
                "guestToken": presented_token,
                "existing": True,
            }
        )

    token = secrets.token_urlsafe(32)
    GuestInstallation.objects.create(
        installation_uuid=installation_uuid,
        token_hash=_hash_token(token),
    )
    return JsonResponse(
        {
            "ok": True,
            "installationUuid": installation_uuid,
            "guestToken": token,
            "existing": False,
        },
        status=201,
    )


@csrf_exempt
@require_POST
def guest_sync(request):
    """Idempotently synchronize guest profiles and transactions by UUID."""
    data, error = _parse_json_body(request)
    if error is not None:
        return error

    installation, auth_error = _authenticate_guest(request, data)
    if auth_error is not None:
        return auth_error

    raw_profiles = data.get("profiles") or []
    raw_transactions = data.get("transactions") or []
    if not isinstance(raw_profiles, list) or not isinstance(raw_transactions, list):
        return JsonResponse(
            {"error": "profiles and transactions must be lists."},
            status=400,
        )

    synced_profile_uuids: list[str] = []
    synced_transaction_uuids: list[str] = []
    failed_profiles: list[dict] = []
    failed_transactions: list[dict] = []

    for item in raw_profiles:
        if not isinstance(item, dict):
            failed_profiles.append({"uuid": None, "error": "Invalid profile object."})
            continue
        prof_uuid = _valid_uuid(item.get("uuid"))
        name = str(item.get("name") or "")[:120]
        opening_balance = _parse_int(item.get("openingBalance"), default=0)
        sync_period = _parse_sync_period(
            item.get("syncPeriodDays")
            if "syncPeriodDays" in item
            else item.get("syncPeriod")
        )
        created_at = _parse_iso_datetime(item.get("createdAt"), default_now=True)
        updated_at = _parse_iso_datetime(item.get("updatedAt"), default_now=True)
        deleted_at = _parse_iso_datetime(item.get("deletedAt"), default_now=False)

        if not prof_uuid or not name.strip() or opening_balance is None or created_at is None or updated_at is None:
            failed_profiles.append(
                {
                    "uuid": item.get("uuid"),
                    "error": "Profile requires valid uuid, name, openingBalance, and timestamps.",
                }
            )
            continue

        with transaction.atomic():
            existing = (
                GuestProfile.objects.select_for_update()
                .filter(uuid=prof_uuid)
                .first()
            )
            if existing is not None:
                if existing.installation_id != installation.pk:
                    failed_profiles.append(
                        {
                            "uuid": prof_uuid,
                            "error": "Profile UUID belongs to another installation.",
                        }
                    )
                    continue
                if deleted_at is not None:
                    logs = GuestImportLog.objects.filter(profile_uuid=prof_uuid)
                    expense_ids = list(
                        logs.exclude(daily_expense_id__isnull=True).values_list(
                            "daily_expense_id", flat=True
                        )
                    )
                    if expense_ids:
                        DailyExpense.objects.filter(pk__in=expense_ids).delete()
                    logs.delete()
                    existing.delete()
                    synced_profile_uuids.append(prof_uuid)
                    continue
                if updated_at >= existing.client_updated_at:
                    existing.name = name
                    existing.opening_balance = opening_balance
                    existing.sync_period_days = sync_period
                    existing.client_updated_at = updated_at
                    existing.deleted_at = deleted_at
                    existing.save(
                        update_fields=[
                            "name",
                            "opening_balance",
                            "sync_period_days",
                            "client_updated_at",
                            "deleted_at",
                            "updated_at",
                        ]
                    )
                    if existing.imported_to_user_id and existing.imported_budget_month_id:
                        _recalculate_profile_expense(
                            existing.imported_to_user,
                            existing,
                            target_month=existing.imported_budget_month,
                        )
            elif deleted_at is not None:
                synced_profile_uuids.append(prof_uuid)
                continue
            else:
                GuestProfile.objects.create(
                    uuid=prof_uuid,
                    installation=installation,
                    name=name,
                    opening_balance=opening_balance,
                    sync_period_days=sync_period,
                    client_created_at=created_at,
                    client_updated_at=updated_at,
                    deleted_at=deleted_at,
                )
        synced_profile_uuids.append(prof_uuid)

    for item in raw_transactions:
        if not isinstance(item, dict):
            failed_transactions.append({"uuid": None, "error": "Invalid transaction object."})
            continue
        tx_uuid = _valid_uuid(item.get("uuid"))
        prof_uuid = _valid_uuid(item.get("profileUuid"))
        tx_type = str(item.get("type") or "").strip().lower()
        amount = _parse_int(item.get("amount"))
        note = str(item.get("note") or "").strip()[:255]
        tx_date = _parse_iso_date(item.get("transactionDate"))
        created_at = _parse_iso_datetime(item.get("createdAt"), default_now=True)
        updated_at = _parse_iso_datetime(item.get("updatedAt"), default_now=True)
        deleted_at = _parse_iso_datetime(item.get("deletedAt"), default_now=False)

        if (
            not tx_uuid
            or not prof_uuid
            or tx_type not in (GuestTransaction.TYPE_IN, GuestTransaction.TYPE_OUT)
            or amount is None
            or amount <= 0
            or tx_date is None
            or created_at is None
            or updated_at is None
        ):
            failed_transactions.append(
                {
                    "uuid": item.get("uuid"),
                    "error": "Transaction requires valid uuid, profileUuid, type, positive integer amount, and date.",
                }
            )
            continue

        if deleted_at is not None:
            existing_tx = (
                GuestTransaction.objects.select_related("profile")
                .filter(uuid=tx_uuid)
                .first()
            )
            if existing_tx is not None and existing_tx.profile.installation_id != installation.pk:
                failed_transactions.append(
                    {"uuid": tx_uuid, "error": "Transaction UUID belongs to another installation."}
                )
                continue
            if existing_tx is not None:
                profile = existing_tx.profile
                existing_tx.delete()
                if profile.imported_to_user_id and profile.imported_budget_month_id:
                    _recalculate_profile_expense(
                        profile.imported_to_user,
                        profile,
                        target_month=profile.imported_budget_month,
                    )
            synced_transaction_uuids.append(tx_uuid)
            continue

        profile = GuestProfile.objects.filter(
            uuid=prof_uuid, installation=installation
        ).first()
        if profile is None:
            failed_transactions.append(
                {
                    "uuid": tx_uuid,
                    "error": "Referenced guest profile has not been synchronized yet.",
                }
            )
            continue

        with transaction.atomic():
            existing = (
                GuestTransaction.objects.select_for_update()
                .select_related("profile")
                .filter(uuid=tx_uuid)
                .first()
            )
            if existing is not None:
                if existing.profile.installation_id != installation.pk:
                    failed_transactions.append(
                        {
                            "uuid": tx_uuid,
                            "error": "Transaction UUID belongs to another installation.",
                        }
                    )
                    continue
                if existing.profile_id != profile.pk:
                    failed_transactions.append(
                        {
                            "uuid": tx_uuid,
                            "error": "Transaction cannot be reassigned to a different profile.",
                        }
                    )
                    continue
                if updated_at >= existing.client_updated_at:
                    existing.transaction_type = tx_type
                    existing.amount = amount
                    existing.note = note
                    existing.transaction_date = tx_date
                    existing.client_updated_at = updated_at
                    existing.deleted_at = deleted_at
                    existing.save(
                        update_fields=[
                            "transaction_type",
                            "amount",
                            "note",
                            "transaction_date",
                            "client_updated_at",
                            "deleted_at",
                            "updated_at",
                        ]
                    )
            else:
                GuestTransaction.objects.create(
                    uuid=tx_uuid,
                    profile=profile,
                    transaction_type=tx_type,
                    amount=amount,
                    note=note,
                    transaction_date=tx_date,
                    client_created_at=created_at,
                    client_updated_at=updated_at,
                    deleted_at=deleted_at,
                )
            if profile.imported_to_user_id and profile.imported_budget_month_id:
                _recalculate_profile_expense(
                    profile.imported_to_user,
                    profile,
                    target_month=profile.imported_budget_month,
                )
        synced_transaction_uuids.append(tx_uuid)

    return JsonResponse(
        {
            "ok": not failed_profiles and not failed_transactions,
            "syncedProfileUuids": synced_profile_uuids,
            "syncedTransactionUuids": synced_transaction_uuids,
            "failedProfiles": failed_profiles,
            "failedTransactions": failed_transactions,
            "serverTime": timezone.now().isoformat(),
        }
    )


@csrf_exempt
@require_GET
def guest_profiles(request):
    """Return synchronized profiles and transactions for this guest installation."""
    installation, auth_error = _authenticate_guest(request)
    if auth_error is not None:
        return auth_error

    include_deleted = request.GET.get("include_deleted") in ("1", "true", "yes")
    profiles_qs = GuestProfile.objects.filter(installation=installation)
    tx_qs = GuestTransaction.objects.filter(profile__installation=installation).select_related("profile")
    if not include_deleted:
        profiles_qs = profiles_qs.filter(deleted_at__isnull=True)
        tx_qs = tx_qs.filter(deleted_at__isnull=True)

    return JsonResponse(
        {
            "profiles": [_serialize_profile(p) for p in profiles_qs],
            "transactions": [_serialize_transaction(t) for t in tx_qs],
        }
    )


@api_login_required
@require_POST
def guest_import_preview(request):
    """Inspect guest profiles against the logged-in user's account for duplicates."""
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    data, error = _parse_json_body(request)
    if error is not None:
        return error

    raw_profiles = data.get("profiles") or []
    if not isinstance(raw_profiles, list):
        return JsonResponse({"error": "profiles must be a list."}, status=400)

    existing_months = list(
        BudgetMonth.objects.filter(user=pocket)
        .select_related("balance")
        .order_by("-year", "-month", "-id")
    )
    imported_logs = list(
        GuestImportLog.objects.filter(user=pocket).values("profile_uuid", "transaction_uuid", "budget_month_id")
    )
    imported_by_profile: dict[str, set[str]] = {}
    imported_month_by_profile: dict[str, int] = {}
    for row in imported_logs:
        prof_uuid = row["profile_uuid"]
        imported_by_profile.setdefault(prof_uuid, set()).add(row["transaction_uuid"])
        if row["budget_month_id"]:
            imported_month_by_profile[prof_uuid] = row["budget_month_id"]

    server_imported_profiles = {
        gp.uuid: gp.imported_budget_month_id
        for gp in GuestProfile.objects.filter(imported_to_user=pocket)
    }

    preview_profiles = []
    for item in raw_profiles:
        if not isinstance(item, dict):
            continue
        prof_uuid = _valid_uuid(item.get("uuid"))
        name = str(item.get("name") or "").strip()
        if not prof_uuid or not name:
            continue
        lower_name = name.lower()
        possible_duplicates = [
            {
                "id": month.pk,
                "name": month.name or month.month_label,
                "monthLabel": month.month_label,
                "balanceName": month.balance.name if month.balance else None,
            }
            for month in existing_months
            if (month.name and month.name.strip().lower() == lower_name)
            or (month.balance and month.balance.name.strip().lower() == lower_name)
        ]
        preview_profiles.append(
            {
                "uuid": prof_uuid,
                "name": name,
                "possibleDuplicates": possible_duplicates,
                "alreadyImportedCount": len(imported_by_profile.get(prof_uuid, set())),
                "importedBudgetMonthId": (
                    imported_month_by_profile.get(prof_uuid)
                    or server_imported_profiles.get(prof_uuid)
                ),
            }
        )

    return JsonResponse(
        {
            "profiles": preview_profiles,
            "existingMonths": [
                {
                    "id": m.pk,
                    "name": m.name or m.month_label,
                    "year": m.year,
                    "month": m.month,
                    "monthLabel": m.month_label,
                    "balanceName": m.balance.name if m.balance else None,
                    "balanceId": m.balance_id,
                }
                for m in existing_months
            ],
        }
    )


def _ensure_import_category(month: BudgetMonth) -> BudgetCategory:
    category, _ = BudgetCategory.objects.get_or_create(
        budget_month=month,
        name=_QUICK_TRACKER_CATEGORY,
        defaults={"estimated_amount": Decimal("0"), "sub_balance": None},
    )
    return category


def _get_or_create_user_installation(pocket) -> GuestInstallation:
    installation = GuestInstallation.objects.filter(linked_user=pocket).first()
    if installation is not None:
        return installation
    inst_uuid = f"acct-{hashlib.sha256(str(pocket.pk).encode('utf-8')).hexdigest()[:32]}"
    installation, _ = GuestInstallation.objects.get_or_create(
        installation_uuid=inst_uuid,
        defaults={
            "token_hash": _hash_token(secrets.token_urlsafe(32)),
            "linked_user": pocket,
        },
    )
    if installation.linked_user_id is None:
        installation.linked_user = pocket
        installation.save(update_fields=["linked_user"])
    return installation


def _compute_profile_totals(profile: GuestProfile) -> tuple[int, int, int]:
    txs = profile.transactions.filter(deleted_at__isnull=True)
    total_income = 0
    total_expense = 0
    for tx in txs:
        if tx.transaction_type == GuestTransaction.TYPE_IN:
            total_income += tx.amount
        else:
            total_expense += tx.amount
    remaining = profile.opening_balance + total_income - total_expense
    return total_income, total_expense, remaining


def _recalculate_profile_expense(
    pocket,
    profile: GuestProfile,
    *,
    target_month: BudgetMonth | None = None,
    import_date: date | None = None,
) -> DailyExpense | None:
    if pocket is None:
        return None
    prior_logs = GuestImportLog.objects.filter(user=pocket, profile_uuid=profile.uuid)
    existing_expense = None
    existing_log = prior_logs.exclude(daily_expense_id__isnull=True).first()
    if existing_log and existing_log.daily_expense_id:
        existing_expense = DailyExpense.objects.filter(pk=existing_log.daily_expense_id).first()

    month = target_month or (existing_expense.budget_month if existing_expense else None) or profile.imported_budget_month
    if month is None:
        return None

    # The Daily Expense row mirrors the profile's current remaining balance,
    # including its opening balance and all income/expense entries.
    _, _, total_balance = _compute_profile_totals(profile)
    expense_date = import_date or (existing_expense.expense_date if existing_expense else None)
    if expense_date is None or expense_date.year != month.year or expense_date.month != month.month:
        today = timezone.localdate()
        last_day = monthrange(month.year, month.month)[1]
        expense_date = date(month.year, month.month, min(today.day, last_day))

    import_category = _ensure_import_category(month)
    profile_import_uuid = f"profile-{hashlib.sha256(profile.uuid.encode('utf-8')).hexdigest()[:56]}"

    if existing_expense is not None and existing_expense.budget_month_id == month.pk:
        existing_expense.category = import_category
        existing_expense.expense_date = expense_date
        existing_expense.amount = Decimal(str(abs(total_balance)))
        existing_expense.note = profile.name
        existing_expense.save(update_fields=["category", "expense_date", "amount", "note"])
        expense = existing_expense
    else:
        prior_expense_ids = list(
            prior_logs.exclude(daily_expense_id__isnull=True).values_list("daily_expense_id", flat=True)
        )
        if prior_expense_ids:
            DailyExpense.objects.filter(pk__in=prior_expense_ids).delete()
        prior_logs.delete()
        expense = DailyExpense.objects.create(
            budget_month=month,
            sub_balance=None,
            category=import_category,
            expense_date=expense_date,
            amount=Decimal(str(abs(total_balance))),
            note=profile.name,
        )
        GuestImportLog.objects.create(
            user=pocket,
            profile_uuid=profile.uuid,
            transaction_uuid=profile_import_uuid,
            transaction_type=(
                GuestTransaction.TYPE_OUT if total_balance >= 0 else GuestTransaction.TYPE_IN
            ),
            budget_month=month,
            daily_expense_id=expense.pk,
        )
    return expense


def _find_user_guest_profile(pocket, prof_uuid: str) -> GuestProfile | None:
    profile = GuestProfile.objects.select_related("installation", "imported_budget_month").filter(
        uuid=prof_uuid,
        deleted_at__isnull=True,
    ).first()
    if profile is None:
        return None
    if profile.imported_to_user_id == pocket.pk:
        return profile
    if profile.installation.linked_user_id == pocket.pk:
        return profile
    if GuestImportLog.objects.filter(user=pocket, profile_uuid=prof_uuid).exists():
        return profile
    return None


@api_login_required
@require_POST
def guest_import(request):
    """Import guest profiles and transactions into the logged-in PMMS account."""
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    data, error = _parse_json_body(request)
    if error is not None:
        return error

    raw_imports = data.get("imports") or []
    if not isinstance(raw_imports, list):
        return JsonResponse({"error": "imports must be a list."}, status=400)

    inst_uuid = _valid_uuid(data.get("installationUuid"))
    provided_installation = (
        GuestInstallation.objects.filter(installation_uuid=inst_uuid).first()
        if inst_uuid
        else None
    )

    results = []
    for entry in raw_imports:
        if not isinstance(entry, dict):
            continue
        profile_data = entry.get("profile") or {}
        transactions_data = entry.get("transactions") or []
        action = str(entry.get("action") or "create_new").strip().lower()
        target_month_id = _parse_int(entry.get("targetBudgetMonthId"))

        prof_uuid = _valid_uuid(profile_data.get("uuid"))
        name = str(profile_data.get("name") or "")[:120]
        opening_balance = _parse_int(profile_data.get("openingBalance"), default=0)
        sync_period = _parse_sync_period(
            profile_data.get("syncPeriodDays")
            if "syncPeriodDays" in profile_data
            else profile_data.get("syncPeriod")
        )
        created_at = _parse_iso_datetime(profile_data.get("createdAt"), default_now=True)

        if not prof_uuid or not name.strip() or opening_balance is None:
            results.append(
                {
                    "profileUuid": profile_data.get("uuid"),
                    "ok": False,
                    "error": "Invalid guest profile data.",
                }
            )
            continue

        if action == "skip":
            results.append(
                {
                    "profileUuid": prof_uuid,
                    "ok": True,
                    "action": "skip",
                    "importedCount": 0,
                    "skippedDuplicateCount": 0,
                }
            )
            continue

        with transaction.atomic():
            server_profile = GuestProfile.objects.filter(uuid=prof_uuid).first()
            target_month: BudgetMonth | None = None

            if action == "merge":
                if not target_month_id:
                    results.append(
                        {
                            "profileUuid": prof_uuid,
                            "ok": False,
                            "error": "targetBudgetMonthId is required to merge.",
                        }
                    )
                    continue
                target_month = BudgetMonth.objects.filter(
                    pk=target_month_id, user=pocket
                ).first()
                if target_month is None:
                    results.append(
                        {
                            "profileUuid": prof_uuid,
                            "ok": False,
                            "error": "Target Main Balance not found.",
                        }
                    )
                    continue
            elif action == "create_new":
                target_month_id = _parse_int(entry.get("targetBudgetMonthId"))
                if target_month_id:
                    target_month = BudgetMonth.objects.filter(
                        pk=target_month_id, user=pocket
                    ).first()
                if target_month is None:
                    results.append(
                        {
                            "profileUuid": prof_uuid,
                            "ok": False,
                            "error": "Choose an existing Main Balance for this import.",
                        }
                    )
                    continue
            else:
                results.append(
                    {
                        "profileUuid": prof_uuid,
                        "ok": False,
                        "error": f"Unsupported import action: {action}",
                    }
                )
                continue

            import_date = _parse_iso_date(entry.get("importDate"))
            if (
                import_date is None
                or import_date.year != target_month.year
                or import_date.month != target_month.month
            ):
                results.append(
                    {
                        "profileUuid": prof_uuid,
                        "ok": False,
                        "error": "Choose a valid date for the offline profile import.",
                    }
                )
                continue

            # Ensure the Quick Tracker profile and all its individual entries
            # are stored in the database so Daily Expense can display and manage them.
            now = timezone.now()
            if server_profile is None:
                installation = provided_installation or _get_or_create_user_installation(pocket)
                server_profile = GuestProfile.objects.create(
                    uuid=prof_uuid,
                    installation=installation,
                    name=name,
                    opening_balance=opening_balance,
                    sync_period_days=sync_period,
                    client_created_at=created_at or now,
                    client_updated_at=_parse_iso_datetime(profile_data.get("updatedAt"), default_now=True) or now,
                    imported_to_user=pocket,
                    imported_budget_month=target_month,
                    imported_at=now,
                )
            else:
                if server_profile.imported_to_user_id not in (None, pocket.pk):
                    results.append(
                        {
                            "profileUuid": prof_uuid,
                            "ok": False,
                            "error": "Profile belongs to another account.",
                        }
                    )
                    continue
                server_profile.name = name
                server_profile.opening_balance = opening_balance
                server_profile.sync_period_days = sync_period
                server_profile.imported_to_user = pocket
                server_profile.imported_budget_month = target_month
                server_profile.imported_at = now
                server_profile.deleted_at = None
                server_profile.save(
                    update_fields=[
                        "name",
                        "opening_balance",
                        "sync_period_days",
                        "imported_to_user",
                        "imported_budget_month",
                        "imported_at",
                        "deleted_at",
                        "updated_at",
                    ]
                )

            imported_tx_uuids: list[str] = []
            for tx in transactions_data:
                if not isinstance(tx, dict):
                    continue
                tx_uuid = _valid_uuid(tx.get("uuid"))
                if not tx_uuid:
                    continue
                if tx.get("deletedAt"):
                    GuestTransaction.objects.filter(uuid=tx_uuid, profile=server_profile).delete()
                    continue
                tx_type = str(tx.get("type") or "").strip().lower()
                amount = _parse_int(tx.get("amount"))
                note = str(tx.get("note") or "").strip()[:255]
                tx_date = _parse_iso_date(tx.get("transactionDate")) or import_date
                tx_created_at = _parse_iso_datetime(tx.get("createdAt"), default_now=True) or now
                tx_updated_at = _parse_iso_datetime(tx.get("updatedAt"), default_now=True) or now
                if (
                    tx_type not in (GuestTransaction.TYPE_IN, GuestTransaction.TYPE_OUT)
                    or amount is None
                    or amount <= 0
                ):
                    continue
                GuestTransaction.objects.update_or_create(
                    uuid=tx_uuid,
                    defaults={
                        "profile": server_profile,
                        "transaction_type": tx_type,
                        "amount": amount,
                        "note": note,
                        "transaction_date": tx_date,
                        "client_created_at": tx_created_at,
                        "client_updated_at": tx_updated_at,
                        "deleted_at": None,
                    },
                )
                imported_tx_uuids.append(tx_uuid)

            expense = _recalculate_profile_expense(
                pocket,
                server_profile,
                target_month=target_month,
                import_date=import_date,
            )
            profile_import_uuid = f"profile-{hashlib.sha256(prof_uuid.encode('utf-8')).hexdigest()[:56]}"
            imported_count = 1 if expense is not None else 0

            results.append(
                {
                    "profileUuid": prof_uuid,
                    "ok": True,
                    "action": action,
                    "budgetMonthId": target_month.pk,
                    "dailyExpenseId": expense.pk if expense else None,
                    "importedCount": imported_count,
                    "skippedDuplicateCount": 0,
                    "importedTransactionUuids": [profile_import_uuid, *imported_tx_uuids],
                }
            )

    return JsonResponse({"ok": all(r.get("ok") for r in results), "results": results})


@api_login_required
@require_GET
def guest_profile_detail(request, profile_uuid: str):
    """Return full database details for a Quick Tracker profile (for Daily Expense Details View)."""
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    prof_uuid = _valid_uuid(profile_uuid)
    if not prof_uuid:
        return JsonResponse({"error": "Invalid profile UUID."}, status=400)

    profile = _find_user_guest_profile(pocket, prof_uuid)
    if profile is None:
        return JsonResponse({"error": "Quick Tracker profile not found."}, status=404)

    total_income, total_expense, remaining = _compute_profile_totals(profile)
    txs = profile.transactions.filter(deleted_at__isnull=True).order_by(
        "-transaction_date", "-client_created_at", "-id"
    )
    return JsonResponse(
        {
            "profile": {
                **_serialize_profile(profile),
                "totalIncome": total_income,
                "totalExpense": total_expense,
                "remainingBalance": remaining,
                "budgetMonthId": profile.imported_budget_month_id,
            },
            "transactions": [_serialize_transaction(t) for t in txs],
        }
    )


@api_login_required
@require_POST
def guest_profile_entry_action(request, profile_uuid: str):
    """Create, update, or delete an individual entry in a Quick Tracker profile from Daily Expense."""
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    prof_uuid = _valid_uuid(profile_uuid)
    if not prof_uuid:
        return JsonResponse({"error": "Invalid profile UUID."}, status=400)

    profile = _find_user_guest_profile(pocket, prof_uuid)
    if profile is None:
        return JsonResponse({"error": "Quick Tracker profile not found."}, status=404)

    data, error = _parse_json_body(request)
    if error is not None:
        return error

    action = str(data.get("action") or "").strip().lower()
    now = timezone.now()

    with transaction.atomic():
        if action == "create":
            tx_uuid = _valid_uuid(data.get("uuid")) or f"tx-{secrets.token_hex(16)}"
            tx_type = str(data.get("type") or "").strip().lower()
            amount = _parse_int(data.get("amount"))
            note = str(data.get("note") or "").strip()[:255]
            tx_date = _parse_iso_date(data.get("transactionDate")) or timezone.localdate()
            if tx_type not in (GuestTransaction.TYPE_IN, GuestTransaction.TYPE_OUT) or amount is None or amount <= 0:
                return JsonResponse({"error": "Provide a valid type ('in' or 'out') and positive amount."}, status=400)
            tx = GuestTransaction.objects.create(
                uuid=tx_uuid,
                profile=profile,
                transaction_type=tx_type,
                amount=amount,
                note=note,
                transaction_date=tx_date,
                client_created_at=now,
                client_updated_at=now,
            )
            profile.client_updated_at = now
            profile.save(update_fields=["client_updated_at", "updated_at"])
            _recalculate_profile_expense(pocket, profile)
            total_income, total_expense, remaining = _compute_profile_totals(profile)
            return JsonResponse(
                {
                    "ok": True,
                    "transaction": _serialize_transaction(tx),
                    "totalIncome": total_income,
                    "totalExpense": total_expense,
                    "remainingBalance": remaining,
                },
                status=201,
            )

        if action == "update":
            tx_uuid = _valid_uuid(data.get("uuid"))
            if not tx_uuid:
                return JsonResponse({"error": "A valid transaction uuid is required."}, status=400)
            tx = GuestTransaction.objects.filter(uuid=tx_uuid, profile=profile).first()
            if tx is None:
                return JsonResponse({"error": "Entry not found."}, status=404)
            tx_type = str(data.get("type") or tx.transaction_type).strip().lower()
            amount = _parse_int(data.get("amount"), default=tx.amount)
            note = str(data.get("note") if "note" in data else tx.note).strip()[:255]
            tx_date = _parse_iso_date(data.get("transactionDate")) or tx.transaction_date
            if tx_type not in (GuestTransaction.TYPE_IN, GuestTransaction.TYPE_OUT) or amount is None or amount <= 0:
                return JsonResponse({"error": "Provide a valid type ('in' or 'out') and positive amount."}, status=400)
            tx.transaction_type = tx_type
            tx.amount = amount
            tx.note = note
            tx.transaction_date = tx_date
            tx.client_updated_at = now
            tx.save(
                update_fields=[
                    "transaction_type",
                    "amount",
                    "note",
                    "transaction_date",
                    "client_updated_at",
                    "updated_at",
                ]
            )
            profile.client_updated_at = now
            profile.save(update_fields=["client_updated_at", "updated_at"])
            _recalculate_profile_expense(pocket, profile)
            total_income, total_expense, remaining = _compute_profile_totals(profile)
            return JsonResponse(
                {
                    "ok": True,
                    "transaction": _serialize_transaction(tx),
                    "totalIncome": total_income,
                    "totalExpense": total_expense,
                    "remainingBalance": remaining,
                }
            )

        if action == "delete":
            tx_uuid = _valid_uuid(data.get("uuid"))
            if not tx_uuid:
                return JsonResponse({"error": "A valid transaction uuid is required."}, status=400)
            deleted, _ = GuestTransaction.objects.filter(uuid=tx_uuid, profile=profile).delete()
            if not deleted:
                return JsonResponse({"error": "Entry not found."}, status=404)
            profile.client_updated_at = now
            profile.save(update_fields=["client_updated_at", "updated_at"])
            _recalculate_profile_expense(pocket, profile)
            total_income, total_expense, remaining = _compute_profile_totals(profile)
            return JsonResponse(
                {
                    "ok": True,
                    "totalIncome": total_income,
                    "totalExpense": total_expense,
                    "remainingBalance": remaining,
                }
            )

    return JsonResponse({"error": f"Unsupported action: {action}"}, status=400)


@api_login_required
@require_POST
def guest_profile_delete(request, profile_uuid: str):
    """Permanently delete a Quick Tracker profile and ALL associated database records."""
    pocket = _pocket_user(request)
    if pocket is None:
        return JsonResponse({"error": "Pocket profile not found."}, status=404)

    prof_uuid = _valid_uuid(profile_uuid)
    if not prof_uuid:
        return JsonResponse({"error": "Invalid profile UUID."}, status=400)

    with transaction.atomic():
        profile = _find_user_guest_profile(pocket, prof_uuid)
        logs = GuestImportLog.objects.filter(user=pocket, profile_uuid=prof_uuid)
        if profile is None and not logs.exists():
            return JsonResponse({"error": "Quick Tracker profile not found."}, status=404)

        all_logs = GuestImportLog.objects.filter(user=pocket, profile_uuid=prof_uuid)
        expense_ids = list(
            all_logs.exclude(daily_expense_id__isnull=True).values_list(
                "daily_expense_id", flat=True
            )
        )
        if expense_ids:
            DailyExpense.objects.filter(pk__in=expense_ids).delete()
        all_logs.delete()
        if profile is not None and profile.imported_to_user_id == pocket.pk:
            profile.transactions.all().delete()
            profile.delete()

    return JsonResponse({"ok": True, "deletedProfileUuid": prof_uuid})
