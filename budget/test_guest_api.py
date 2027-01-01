"""Tests for Quick Offline Money Tracker guest sync and account import APIs."""

import json

from django.contrib.auth.models import User
from django.test import Client, TestCase

from budget.models import (
    Balance,
    BudgetMonth,
    DailyExpense,
    GuestImportLog,
    GuestProfile,
    GuestTransaction,
    InputBalance,
    PocketUser,
)


class GuestTrackerApiTests(TestCase):
    def setUp(self):
        self.client = Client(enforce_csrf_checks=True)
        self.user = User.objects.create_user(
            username="guest-import-user",
            email="guest-import@example.com",
            password="Secure-test-pass-123!",
        )
        self.pocket = PocketUser.objects.create(
            name="Guest Import User",
            email=self.user.email,
            auth_user=self.user,
        )

    def _register_guest(self, installation_uuid="inst-uuid-0001"):
        res = self.client.post(
            "/api/v1/guest/register/",
            data=json.dumps({"installationUuid": installation_uuid}),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
        )
        self.assertEqual(res.status_code, 201)
        data = res.json()
        return data["installationUuid"], data["guestToken"]

    def _sync(self, inst_uuid, token, profiles, transactions):
        return self.client.post(
            "/api/v1/guest/sync/",
            data=json.dumps({"profiles": profiles, "transactions": transactions}),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_X_GUEST_INSTALLATION=inst_uuid,
            HTTP_X_GUEST_TOKEN=token,
        )

    def _login_user(self):
        csrf_res = self.client.get("/api/v1/csrf/", secure=True, HTTP_HOST="testserver")
        csrf_token = csrf_res.json()["csrfToken"]
        login_res = self.client.post(
            "/api/v1/auth/login/",
            {"username": self.user.username, "password": "Secure-test-pass-123!"},
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(login_res.status_code, 200)
        # Re-fetch CSRF token after login rotation.
        csrf_res = self.client.get("/api/v1/csrf/", secure=True, HTTP_HOST="testserver")
        return csrf_res.json()["csrfToken"]

    def test_register_and_reject_hijack_without_token(self):
        inst_uuid, token = self._register_guest("inst-uuid-hijack-1")
        bad = self.client.post(
            "/api/v1/guest/register/",
            data=json.dumps({"installationUuid": inst_uuid}),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
        )
        self.assertEqual(bad.status_code, 403)

        ok = self.client.post(
            "/api/v1/guest/register/",
            data=json.dumps({"installationUuid": inst_uuid}),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_X_GUEST_TOKEN=token,
        )
        self.assertEqual(ok.status_code, 200)
        self.assertTrue(ok.json()["existing"])

    def test_sync_profiles_transactions_idempotent_update_and_soft_delete(self):
        inst_uuid, token = self._register_guest("inst-uuid-sync-1")

        profiles = [
            {
                "uuid": "prof-uuid-1",
                "name": "Daily Cash",
                "openingBalance": 50000,
                "createdAt": "2026-12-01T08:00:00Z",
                "updatedAt": "2026-12-01T08:00:00Z",
            },
            {
                "uuid": "prof-uuid-2",
                "name": "Daily Cash",  # Duplicate name allowed
                "openingBalance": 0,
                "createdAt": "2026-12-01T09:00:00Z",
                "updatedAt": "2026-12-01T09:00:00Z",
            },
        ]
        transactions = [
            {
                "uuid": "tx-uuid-1",
                "profileUuid": "prof-uuid-1",
                "type": "in",
                "amount": 20000,
                "note": "Pocket money",
                "transactionDate": "2026-12-01",
                "createdAt": "2026-12-01T10:00:00Z",
                "updatedAt": "2026-12-01T10:00:00Z",
            },
            {
                "uuid": "tx-uuid-2",
                "profileUuid": "prof-uuid-1",
                "type": "out",
                "amount": 15000,
                "note": "Lunch",
                "transactionDate": "2026-12-01",
                "createdAt": "2026-12-01T12:00:00Z",
                "updatedAt": "2026-12-01T12:00:00Z",
            },
            {
                "uuid": "tx-uuid-3",
                "profileUuid": "prof-uuid-1",
                "type": "out",
                "amount": 5000,
                "note": "Bus",
                "transactionDate": "2026-12-01",
                "createdAt": "2026-12-01T18:00:00Z",
                "updatedAt": "2026-12-01T18:00:00Z",
            },
        ]

        res1 = self._sync(inst_uuid, token, profiles, transactions)
        self.assertEqual(res1.status_code, 200)
        body1 = res1.json()
        self.assertTrue(body1["ok"])
        self.assertEqual(len(body1["syncedProfileUuids"]), 2)
        self.assertEqual(len(body1["syncedTransactionUuids"]), 3)
        self.assertEqual(GuestProfile.objects.count(), 2)
        self.assertEqual(GuestTransaction.objects.count(), 3)

        # Retry the exact same sync payload -> zero duplicates.
        res2 = self._sync(inst_uuid, token, profiles, transactions)
        self.assertEqual(res2.status_code, 200)
        self.assertEqual(GuestProfile.objects.count(), 2)
        self.assertEqual(GuestTransaction.objects.count(), 3)

        # Edit tx-uuid-2 and soft-delete tx-uuid-3.
        updated_txs = [
            {
                **transactions[1],
                "amount": 12000,
                "note": "Lunch updated",
                "updatedAt": "2026-12-02T10:00:00Z",
            },
            {
                **transactions[2],
                "updatedAt": "2026-12-02T10:05:00Z",
                "deletedAt": "2026-12-02T10:05:00Z",
            },
        ]
        res3 = self._sync(inst_uuid, token, [], updated_txs)
        self.assertEqual(res3.status_code, 200)
        self.assertTrue(res3.json()["ok"])

        tx2 = GuestTransaction.objects.get(uuid="tx-uuid-2")
        self.assertEqual(tx2.amount, 12000)
        self.assertEqual(tx2.note, "Lunch updated")
        # Deleted transactions are permanently removed from the database.
        self.assertFalse(GuestTransaction.objects.filter(uuid="tx-uuid-3").exists())

        # GET excludes deleted entries.
        fetch = self.client.get(
            "/api/v1/guest/profiles/",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_X_GUEST_INSTALLATION=inst_uuid,
            HTTP_X_GUEST_TOKEN=token,
        )
        self.assertEqual(fetch.status_code, 200)
        self.assertEqual(len(fetch.json()["profiles"]), 2)
        self.assertEqual(len(fetch.json()["transactions"]), 2)

    def test_cross_installation_isolation_and_missing_profile(self):
        inst1, token1 = self._register_guest("inst-uuid-iso-1")
        inst2, token2 = self._register_guest("inst-uuid-iso-2")

        res1 = self._sync(
            inst1,
            token1,
            [
                {
                    "uuid": "prof-iso-uuid",
                    "name": "Private",
                    "openingBalance": 1000,
                    "createdAt": "2026-12-01T00:00:00Z",
                    "updatedAt": "2026-12-01T00:00:00Z",
                }
            ],
            [],
        )
        self.assertTrue(res1.json()["ok"])

        # Another installation cannot overwrite prof-iso-uuid.
        res2 = self._sync(
            inst2,
            token2,
            [
                {
                    "uuid": "prof-iso-uuid",
                    "name": "Hijacked",
                    "openingBalance": 999999,
                    "createdAt": "2026-12-01T00:00:00Z",
                    "updatedAt": "2026-12-05T00:00:00Z",
                }
            ],
            [
                {
                    "uuid": "tx-orphan-uuid",
                    "profileUuid": "prof-missing-uuid",
                    "type": "out",
                    "amount": 500,
                    "transactionDate": "2026-12-01",
                    "createdAt": "2026-12-01T00:00:00Z",
                    "updatedAt": "2026-12-01T00:00:00Z",
                }
            ],
        )
        body = res2.json()
        self.assertFalse(body["ok"])
        self.assertEqual(len(body["failedProfiles"]), 1)
        self.assertEqual(len(body["failedTransactions"]), 1)
        self.assertEqual(GuestProfile.objects.get(uuid="prof-iso-uuid").name, "Private")

    def test_import_preview_and_idempotent_account_import(self):
        existing_balance = Balance.objects.create(user=self.pocket, name="Main Wallet")
        BudgetMonth.objects.create(
            user=self.pocket,
            balance=existing_balance,
            name="Trip Fund",
            year=2026,
            month=12,
            category="Travel",
            total_money=100000,
        )

        csrf_token = self._login_user()

        preview_res = self.client.post(
            "/api/v1/guest/import/preview/",
            data=json.dumps(
                {
                    "profiles": [
                        {
                            "uuid": "imp-prof-uuid-1",
                            "name": "Trip Fund",
                            "openingBalance": 25000,
                            "transactionCount": 2,
                        }
                    ]
                }
            ),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(preview_res.status_code, 200)
        preview_profile = preview_res.json()["profiles"][0]
        self.assertEqual(len(preview_profile["possibleDuplicates"]), 1)

        import_payload = {
            "imports": [
                {
                    "action": "create_new",
                    "targetBudgetMonthId": preview_res.json()["existingMonths"][0]["id"],
                    "importDate": "2026-12-10",
                    "profile": {
                        "uuid": "imp-prof-uuid-1",
                        "name": "Trip Fund",
                        "openingBalance": 25000,
                        "createdAt": "2026-12-10T08:00:00Z",
                    },
                    "transactions": [
                        {
                            "uuid": "imp-tx-in-1",
                            "type": "in",
                            "amount": 10000,
                            "note": "Bonus",
                            "transactionDate": "2026-12-10",
                        },
                        {
                            "uuid": "imp-tx-out-1",
                            "type": "out",
                            "amount": 4000,
                            "note": "Coffee",
                            "transactionDate": "2026-12-10",
                        },
                    ],
                }
            ]
        }

        imp1 = self.client.post(
            "/api/v1/guest/import/",
            data=json.dumps(import_payload),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(imp1.status_code, 200)
        r1 = imp1.json()["results"][0]
        self.assertTrue(r1["ok"], r1)
        self.assertEqual(r1["importedCount"], 1)
        self.assertEqual(BudgetMonth.objects.filter(user=self.pocket).count(), 1)
        self.assertEqual(DailyExpense.objects.count(), 1)
        synced = DailyExpense.objects.first()
        self.assertEqual(synced.note, "Trip Fund")
        self.assertEqual(synced.amount, 31000)
        self.assertEqual(GuestProfile.objects.filter(uuid="imp-prof-uuid-1").count(), 1)
        self.assertEqual(GuestTransaction.objects.filter(profile__uuid="imp-prof-uuid-1").count(), 2)
        self.assertEqual(GuestImportLog.objects.filter(user=self.pocket).count(), 1)

        # Retry import -> completely idempotent, zero duplicate expenses or transactions.
        imp2 = self.client.post(
            "/api/v1/guest/import/",
            data=json.dumps(import_payload),
            content_type="application/json",
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(imp2.status_code, 200)
        self.assertTrue(imp2.json()["results"][0]["ok"])
        self.assertEqual(DailyExpense.objects.count(), 1)
        self.assertEqual(GuestTransaction.objects.filter(profile__uuid="imp-prof-uuid-1").count(), 2)
        self.assertEqual(BudgetMonth.objects.filter(user=self.pocket).count(), 1)
