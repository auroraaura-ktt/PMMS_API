"""Tests for Quick Tracker requirements (exact name, DB persistence, CRUD, complete delete) and Main Balance API."""

from datetime import date
import json

from django.contrib.auth.models import User
from django.test import Client, TestCase

from budget.models import (
    Balance,
    BudgetCategory,
    BudgetMonth,
    DailyExpense,
    GuestImportLog,
    GuestInstallation,
    GuestProfile,
    GuestTransaction,
    PocketUser,
)
from budget.services.report_service import generate_monthly_report


class QuickTrackerRequirementsTests(TestCase):
    def setUp(self):
        self.client = Client(enforce_csrf_checks=True)
        self.user = User.objects.create_user(
            username="qt-user",
            email="qt-user@example.com",
            password="Secure-test-pass-123!",
        )
        self.pocket = PocketUser.objects.create(
            name="QT User",
            email=self.user.email,
            auth_user=self.user,
        )
        self.balance = Balance.objects.create(user=self.pocket, name="Main Wallet")
        self.month = BudgetMonth.objects.create(
            name="December 2026",
            user=self.pocket,
            balance=self.balance,
            year=2026,
            month=12,
            category="Salary",
            total_money=500000,
        )
        self.client.force_login(self.user)

    def _csrf(self):
        return self.client.get("/api/v1/csrf/", secure=True, HTTP_HOST="testserver").json()["csrfToken"]

    def _post_json(self, url, payload):
        return self.client.post(
            url,
            data=json.dumps(payload),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=self._csrf(),
        )

    def test_import_preview_includes_main_balance_id_for_offline_profiles(self):
        response = self._post_json(
            "/api/v1/guest/import/preview/",
            {"profiles": []},
        )

        self.assertEqual(response.status_code, 200, response.content.decode())
        month = response.json()["existingMonths"][0]
        self.assertEqual(month["balanceId"], self.balance.pk)

    def test_import_preserves_exact_name_stores_all_entries_and_supports_full_crud(self):
        exact_name = "  My Custom Wallet!  "
        imp = self._post_json(
            "/api/v1/guest/import/",
            {
                "imports": [
                    {
                        "action": "create_new",
                        "targetBudgetMonthId": self.month.pk,
                        "importDate": "2026-12-15",
                        "profile": {
                            "uuid": "qt-prof-crud-1",
                            "name": exact_name,
                            "openingBalance": 10000,
                            "syncPeriodDays": 3,
                            "createdAt": "2026-12-15T08:00:00Z",
                        },
                        "transactions": [
                            {
                                "uuid": "qt-tx-in-1",
                                "type": "in",
                                "amount": 5000,
                                "note": "Gift",
                                "transactionDate": "2026-12-15",
                            },
                            {
                                "uuid": "qt-tx-out-1",
                                "type": "out",
                                "amount": 3000,
                                "note": "Tea",
                                "transactionDate": "2026-12-15",
                            },
                        ],
                    }
                ]
            },
        )
        self.assertEqual(imp.status_code, 200, imp.content.decode())
        self.assertTrue(imp.json()["ok"])

        # Exact name preserved & all records persisted in DB.
        profile = GuestProfile.objects.get(uuid="qt-prof-crud-1")
        self.assertEqual(profile.name, exact_name)
        self.assertEqual(profile.sync_period_days, 3)
        self.assertEqual(GuestTransaction.objects.filter(profile=profile).count(), 2)
        expense = DailyExpense.objects.get(budget_month=self.month)
        self.assertEqual(expense.note, exact_name)
        self.assertEqual(expense.amount, 12000)  # opening 10000 + net transactions 2000

        # Read detail via Daily Expense endpoint.
        detail = self.client.get(
            "/api/v1/guest/profiles/qt-prof-crud-1/detail/",
            secure=True,
            HTTP_HOST="testserver",
        )
        self.assertEqual(detail.status_code, 200)
        djson = detail.json()
        self.assertEqual(djson["profile"]["name"], exact_name)
        self.assertEqual(djson["profile"]["openingBalance"], 10000)
        self.assertEqual(djson["profile"]["remainingBalance"], 12000)
        self.assertEqual(len(djson["transactions"]), 2)

        # Create entry via Daily Expense endpoint.
        created = self._post_json(
            "/api/v1/guest/profiles/qt-prof-crud-1/entries/",
            {
                "action": "create",
                "uuid": "qt-tx-out-2",
                "type": "out",
                "amount": 2000,
                "note": "Snack",
                "transactionDate": "2026-12-16",
            },
        )
        self.assertEqual(created.status_code, 201)
        self.assertEqual(created.json()["remainingBalance"], 10000)
        expense.refresh_from_db()
        self.assertEqual(expense.amount, 10000)

        # The Daily Expense amount follows the profile opening balance plus
        # income and expenses, and the profile name remains byte-for-byte.
        self.assertEqual(expense.note, exact_name)

        # Update entry.
        updated = self._post_json(
            "/api/v1/guest/profiles/qt-prof-crud-1/entries/",
            {
                "action": "update",
                "uuid": "qt-tx-out-2",
                "type": "out",
                "amount": 4000,
                "note": "Snack updated",
                "transactionDate": "2026-12-16",
            },
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json()["remainingBalance"], 8000)
        expense.refresh_from_db()
        self.assertEqual(expense.amount, 8000)

        # Delete entry.
        deleted_entry = self._post_json(
            "/api/v1/guest/profiles/qt-prof-crud-1/entries/",
            {"action": "delete", "uuid": "qt-tx-out-2"},
        )
        self.assertEqual(deleted_entry.status_code, 200)
        self.assertEqual(deleted_entry.json()["remainingBalance"], 12000)
        expense.refresh_from_db()
        self.assertEqual(expense.amount, 12000)

        # Complete profile deletion removes EVERYTHING from database.
        del_prof = self._post_json(
            "/api/v1/guest/profiles/qt-prof-crud-1/delete/",
            {},
        )
        self.assertEqual(del_prof.status_code, 200)
        self.assertFalse(GuestProfile.objects.filter(uuid="qt-prof-crud-1").exists())
        self.assertFalse(GuestTransaction.objects.filter(profile__uuid="qt-prof-crud-1").exists())
        self.assertFalse(GuestImportLog.objects.filter(profile_uuid="qt-prof-crud-1").exists())
        self.assertFalse(DailyExpense.objects.filter(budget_month=self.month).exists())

    def test_zero_budget_category_and_zero_expense_are_excluded_from_reports(self):
        BudgetCategory.objects.create(
            budget_month=self.month,
            name="Zero Category",
            estimated_amount=0,
            period_index=None,
        )
        category = BudgetCategory.objects.create(
            budget_month=self.month,
            name="Zero Expense Category",
            estimated_amount=1000,
            period_index=None,
        )
        DailyExpense.objects.create(
            budget_month=self.month,
            category=category,
            expense_date=date(2026, 12, 15),
            amount=0,
            note="Should not report",
        )

        report = generate_monthly_report(self.month.pk)
        report_category_names = [item.category_name for item in report.period_reports]

        self.assertNotIn("Zero Category", report_category_names)
        self.assertEqual(report.direct_actual_spent, 0)
        self.assertEqual(report.main_transaction_count, 0)

    def test_create_main_balance_handles_commas_month_name_and_missing_wallet_group(self):
        # Remove existing wallet groups to test automatic fallback.
        self.month.delete()
        self.balance.delete()
        token = self._csrf()
        res = self.client.post(
            "/api/v1/dashboard/actions/",
            {
                "action": "create_budget",
                "name": "January 2027",
                "balance": "",
                "year": "2027",
                "month": "January",
                "total_money": "250,000",
                "category": "",
            },
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=token,
        )
        self.assertEqual(res.status_code, 200, res.content.decode())
        self.assertTrue(res.json()["ok"])
        created = BudgetMonth.objects.get(pk=res.json()["id"])
        self.assertEqual(created.name, "January 2027")
        self.assertEqual(created.month, 1)
        self.assertEqual(created.total_money, 250000)
        self.assertEqual(created.category, "General")
        self.assertIsNotNone(created.balance)
