"""API endpoints for Quick Offline Money Tracker (guest sync & account import)."""

from __future__ import annotations

import hashlib
import hmac
import json
import re
import secrets
from datetime import date, datetime
from decimal import Decimal

from django.db import transaction
from django.http import JsonResponse
from django.utils import timezone
from django.utils.dateparse import parse_date, parse_datetime
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_POST

from budget.api import _pocket_user, api_login_required
from budget.models import (
    Balance,
    BudgetCategory,
    BudgetMonth,
    DailyExpense,
    GuestImportLog,
    GuestInstallation,
    GuestProfile,
    GuestTransaction,
    InputBalance,
)

_SAFE_UUID_RE = re.compile(r"^[A-Za-z0-9._-]{8,64}$")
_QUICK_TRACKER_LABEL = "Quick Offline Tracker"
_QUICK_TRACKER_CATEGORY = "Quick Tracker"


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
        name = str(item.get("name") or "").strip()[:120]
        opening_balance = _parse_int(item.get("openingBalance"), default=0)
        created_at = _parse_iso_datetime(item.get("createdAt"), default_now=True)
        updated_at = _parse_iso_datetime(item.get("updatedAt"), default_now=True)
        deleted_at = _parse_iso_datetime(item.get("deletedAt"), default_now=False)

        if not prof_uuid or not name or opening_balance is None or created_at is None or updated_at is None:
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
                if updated_at >= existing.client_updated_at:
                    existing.name = name
                    existing.opening_balance = opening_balance
                    existing.client_updated_at = updated_at
                    existing.deleted_at = deleted_at
                    existing.save(
                        update_fields=[
                            "name",
                            "opening_balance",
                            "client_updated_at",
                            "deleted_at",
                            "updated_at",
                        ]
                    )
            else:
                GuestProfile.objects.create(
                    uuid=prof_uuid,
                    installation=installation,
                    name=name,
                    opening_balance=opening_balance,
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
                    "monthLabel": m.month_label,
                    "balanceName": m.balance.name if m.balance else None,
                }
                for m in existing_months
            ],
        }
    )


def _ensure_import_wallet(pocket) -> Balance:
    balance, _ = Balance.objects.get_or_create(
        user=pocket,
        name=_QUICK_TRACKER_LABEL,
    )
    return balance


def _ensure_import_category(month: BudgetMonth) -> BudgetCategory:
    category, _ = BudgetCategory.objects.get_or_create(
        budget_month=month,
        name=_QUICK_TRACKER_CATEGORY,
        defaults={"estimated_amount": Decimal("0"), "sub_balance": None},
    )
    return category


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

    results = []
    for entry in raw_imports:
        if not isinstance(entry, dict):
            continue
        profile_data = entry.get("profile") or {}
        transactions_data = entry.get("transactions") or []
        action = str(entry.get("action") or "create_new").strip().lower()
        target_month_id = _parse_int(entry.get("targetBudgetMonthId"))

        prof_uuid = _valid_uuid(profile_data.get("uuid"))
        name = str(profile_data.get("name") or "").strip()[:100]
        opening_balance = _parse_int(profile_data.get("openingBalance"), default=0)
        created_at = _parse_iso_datetime(profile_data.get("createdAt"), default_now=True)

        if not prof_uuid or not name or opening_balance is None:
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
                # Check if this profile UUID was already imported to avoid duplicating BudgetMonth on retry.
                prior_log = (
                    GuestImportLog.objects.filter(
                        user=pocket,
                        profile_uuid=prof_uuid,
                        budget_month__isnull=False,
                    )
                    .select_related("budget_month")
                    .first()
                )
                if prior_log is not None and prior_log.budget_month is not None:
                    target_month = prior_log.budget_month
                elif (
                    server_profile is not None
                    and server_profile.imported_to_user_id == pocket.pk
                    and server_profile.imported_budget_month_id is not None
                ):
                    target_month = server_profile.imported_budget_month
                else:
                    wallet = _ensure_import_wallet(pocket)
                    month_dt = created_at or timezone.now()
                    target_month = BudgetMonth.objects.create(
                        user=pocket,
                        balance=wallet,
                        name=name,
                        year=month_dt.year,
                        month=month_dt.month,
                        category=_QUICK_TRACKER_LABEL,
                        total_money=Decimal(str(max(0, opening_balance))),
                    )
            else:
                results.append(
                    {
                        "profileUuid": prof_uuid,
                        "ok": False,
                        "error": f"Unsupported import action: {action}",
                    }
                )
                continue

            import_category = _ensure_import_category(target_month)
            imported_count = 0
            skipped_duplicate_count = 0
            imported_tx_uuids: list[str] = []

            for tx in transactions_data:
                if not isinstance(tx, dict):
                    continue
                if tx.get("deletedAt"):
                    continue
                tx_uuid = _valid_uuid(tx.get("uuid"))
                tx_type = str(tx.get("type") or "").strip().lower()
                amount = _parse_int(tx.get("amount"))
                note = str(tx.get("note") or "").strip()[:255]
                tx_date = _parse_iso_date(tx.get("transactionDate")) or timezone.localdate()

                if (
                    not tx_uuid
                    or tx_type not in (GuestTransaction.TYPE_IN, GuestTransaction.TYPE_OUT)
                    or amount is None
                    or amount <= 0
                ):
                    continue

                if GuestImportLog.objects.filter(
                    user=pocket, transaction_uuid=tx_uuid
                ).exists():
                    skipped_duplicate_count += 1
                    imported_tx_uuids.append(tx_uuid)
                    continue

                input_balance_id = None
                daily_expense_id = None
                if tx_type == GuestTransaction.TYPE_IN:
                    input_entry = InputBalance.objects.create(
                        budget_month=target_month,
                        category="Money In (Guest)",
                        amount=Decimal(str(amount)),
                        note=note,
                    )
                    input_balance_id = input_entry.pk
                else:
                    expense = DailyExpense.objects.create(
                        budget_month=target_month,
                        sub_balance=None,
                        category=import_category,
                        expense_date=tx_date,
                        amount=Decimal(str(amount)),
                        note=note or None,
                    )
                    daily_expense_id = expense.pk

                GuestImportLog.objects.create(
                    user=pocket,
                    profile_uuid=prof_uuid,
                    transaction_uuid=tx_uuid,
                    transaction_type=tx_type,
                    budget_month=target_month,
                    input_balance_id=input_balance_id,
                    daily_expense_id=daily_expense_id,
                )
                imported_count += 1
                imported_tx_uuids.append(tx_uuid)

            if server_profile is not None:
                server_profile.imported_to_user = pocket
                server_profile.imported_budget_month = target_month
                server_profile.imported_at = timezone.now()
                server_profile.save(
                    update_fields=[
                        "imported_to_user",
                        "imported_budget_month",
                        "imported_at",
                        "updated_at",
                    ]
                )

            results.append(
                {
                    "profileUuid": prof_uuid,
                    "ok": True,
                    "action": action,
                    "budgetMonthId": target_month.pk,
                    "importedCount": imported_count,
                    "skippedDuplicateCount": skipped_duplicate_count,
                    "importedTransactionUuids": imported_tx_uuids,
                }
            )

    return JsonResponse({"ok": all(r.get("ok") for r in results), "results": results})
