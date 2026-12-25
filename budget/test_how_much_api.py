from decimal import Decimal
from unittest.mock import patch

from django.contrib.auth.models import User
from django.test import TestCase
from django.urls import reverse

from budget.models import (
    Balance,
    BudgetCategory,
    BudgetMonth,
    CategoryGroupFeedback,
    CategoryGroupReview,
    DailyExpense,
    PocketUser,
)


class HowMuchApiTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(
            username="how-much-user", password="Passw0rd!x"
        )
        self.profile = PocketUser.objects.create(
            name="How Much User", email="how-much@example.com", auth_user=self.user
        )
        self.wallet = Balance.objects.create(user=self.profile, name="Everyday")
        self.month = BudgetMonth.objects.create(
            user=self.profile, balance=self.wallet, year=2026, month=12,
            total_money=Decimal("1000"),
        )
        self.category = BudgetCategory.objects.create(
            budget_month=self.month, name="Food", estimated_amount=Decimal("100")
        )
        DailyExpense.objects.create(
            budget_month=self.month,
            category=self.category,
            expense_date="2026-12-10",
            amount=Decimal("-125"),
            note="Lunch",
        )

    def test_how_much_is_authenticated_and_scoped_to_selected_balances(self):
        response = self.client.get(
            reverse("budget:api_how_much"),
            {"year": "2026", "month": "12", "main_balance_id": "all"},
        )
        self.assertEqual(response.status_code, 401)

        self.client.force_login(self.user)
        with patch(
            "budget.services.how_much_service.predict_category_group",
            return_value={
                "group": "Food",
                "confidence": 1.0,
                "method": "exact",
                "review_status": "approved",
            },
        ):
            response = self.client.get(
                reverse("budget:api_how_much"),
                {"year": "2026", "month": "12", "main_balance_id": "all"},
            )

        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(data["totals"]["budget"], "100")
        self.assertEqual(data["totals"]["actual"], "125")
        self.assertEqual(data["totals"]["remaining"], "-25")
        self.assertEqual(data["groups"][0]["status"], "Over Budget")
        self.assertEqual(data["balances"], [{"id": self.month.pk, "name": "December 2026"}])

    def test_how_much_rejects_another_users_balance(self):
        other = User.objects.create_user(username="other-user", password="Passw0rd!x")
        other_profile = PocketUser.objects.create(
            name="Other User", email="other@example.com", auth_user=other
        )
        other_month = BudgetMonth.objects.create(
            user=other_profile, year=2026, month=12, total_money=Decimal("1")
        )
        self.client.force_login(self.user)

        response = self.client.get(
            reverse("budget:api_how_much"),
            {"year": "2026", "month": "12", "main_balance_id": str(other_month.pk)},
        )

        self.assertEqual(response.status_code, 404)

    def test_review_feedback_is_saved_only_after_opt_in(self):
        self.client.force_login(self.user)
        review_url = reverse("budget:api_category_group_review")
        learning_url = reverse("budget:api_ai_learning")
        review = {
            "category_name": "Food",
            "side": "actual",
            "decision": "manual",
            "group_name": "Meals",
            "feedback_text": "Lunch and groceries",
        }
        response = self.client.post(review_url, review)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(CategoryGroupReview.objects.get().group_name, "Meals")
        self.assertEqual(CategoryGroupFeedback.objects.count(), 0)

        response = self.client.post(learning_url, {"enabled": "true"})
        self.assertEqual(response.status_code, 200)
        self.client.post(review_url, {**review, "group_name": "Dining"})

        self.assertEqual(CategoryGroupFeedback.objects.count(), 1)
        self.assertEqual(CategoryGroupFeedback.objects.get().group_name, "Dining")

    def test_review_rejects_invalid_decisions(self):
        self.client.force_login(self.user)
        response = self.client.post(
            reverse("budget:api_category_group_review"),
            {"category_name": "Food", "side": "actual", "decision": "unknown"},
        )
        self.assertEqual(response.status_code, 400)
