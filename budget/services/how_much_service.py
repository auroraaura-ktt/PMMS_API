"""Build the grouped budget-versus-actual analysis used by the web dashboard."""

from collections import defaultdict
from decimal import Decimal

from budget.models import BudgetCategory, CategoryGroupReview, DailyExpense
from budget.services.grouping_model_service import predict_category_group

ZERO = Decimal("0")


def _review_data(review):
    if review is None:
        return None
    return {
        "decision": review.decision,
        "groupName": review.group_name,
        "feedbackText": review.feedback_text,
    }


def _review_row(category_name, side, prediction, review):
    if review and review.decision != "rejected":
        status = "confirmed"
    elif prediction and prediction.get("method") == "ml":
        status = prediction.get("review_status", "needs_review")
    else:
        status = "unclassified" if not prediction else "approved"
    return {
        "categoryName": category_name,
        "side": side,
        "suggestedGroup": prediction["group"] if prediction else "",
        "predictionMethod": prediction.get("method", "none") if prediction else "none",
        "confidencePercent": round(prediction["confidence"] * 100, 1) if prediction else None,
        "reviewStatus": status,
        "review": _review_data(review),
    }


def build_how_much_analysis(pocket_user, selected_months):
    """Return owner-scoped groups and totals for selected Main Balances."""
    month_ids = [item.pk for item in selected_months]
    actual_rows = list(
        DailyExpense.objects.filter(budget_month_id__in=month_ids)
        .select_related("category")
        .order_by("expense_date", "id")
    )
    budgets = [
        item for item in BudgetCategory.objects.filter(budget_month_id__in=month_ids).order_by("name", "id")
        if (item.estimated_amount or ZERO) > ZERO
    ]
    reviews = {
        (item.side, item.category_name.casefold()): item
        for item in CategoryGroupReview.objects.filter(user=pocket_user)
    }

    def classify(name, side):
        review = reviews.get((side, name.casefold()))
        if review:
            if review.decision == "rejected":
                return None, review
            return {"group": review.group_name, "confidence": 1.0, "method": "user_review"}, review
        return predict_category_group(name), None

    budget_groups, budget_review_rows = {}, {}
    for budget in budgets:
        prediction, review = classify(budget.name, "budget")
        applied = prediction if prediction and (
            review or prediction.get("method") in {"exact", "normalized_exact"}
            or prediction.get("review_status") == "auto_grouped"
        ) else None
        budget_review_rows.setdefault(
            budget.name.casefold(), _review_row(budget.name, "budget", prediction, review)
        )
        label = applied["group"] if applied else f"__category_{budget.pk}"
        budget_groups.setdefault(label, []).append(budget)

    actual_groups, actual_review_rows = {}, {}
    for row in actual_rows:
        name = row.category.name
        prediction, review = classify(name, "actual")
        applied = prediction if prediction and (
            review or prediction.get("method") in {"exact", "normalized_exact"}
            or prediction.get("review_status") == "auto_grouped"
        ) else None
        label = applied["group"] if applied else f"Unclassified: {name}"
        group = actual_groups.setdefault(
            label, {"amount": ZERO, "records": [], "names": set(), "reviews": {}}
        )
        group["amount"] += abs(row.amount)
        group["records"].append(row)
        group["names"].add(name)
        item = _review_row(name, "actual", prediction, review)
        group["reviews"].setdefault(name.casefold(), item)
        actual_review_rows.setdefault(name.casefold(), item)

    groups = []
    for label, group_budgets in budget_groups.items():
        actual = actual_groups.get(label, {"amount": ZERO, "records": [], "names": set(), "reviews": {}})
        planned = sum((item.estimated_amount or ZERO for item in group_budgets), ZERO)
        amount = actual["amount"]
        status = "No Spending" if not amount else (
            "Budget Reached" if amount == planned else (
                "Over Budget" if amount > planned else "Within Budget"
            )
        )
        breakdown = defaultdict(lambda: ZERO)
        for row in actual["records"]:
            breakdown[row.category.name] += abs(row.amount)
        groups.append({
            "name": label if not label.startswith("__category_") else group_budgets[0].name,
            "budgetName": ", ".join(item.name for item in group_budgets),
            "budgetRecords": [{"name": item.name, "amount": str(item.estimated_amount or ZERO)} for item in group_budgets],
            "actualBreakdown": [{"name": name, "amount": str(value)} for name, value in sorted(breakdown.items())],
            "actualNames": sorted(actual["names"]),
            "budget": str(planned),
            "actual": str(amount),
            "remaining": str(planned - amount),
            "percentage": float(amount / planned * 100) if planned else 0.0,
            "status": status,
            "reviewRows": list(actual["reviews"].values()),
            "matchReason": "ML category group" if amount else "No actual match",
            "matchEvidence": label if amount else "",
        })

    for label, actual in actual_groups.items():
        if label in budget_groups:
            continue
        breakdown = defaultdict(lambda: ZERO)
        for row in actual["records"]:
            breakdown[row.category.name] += abs(row.amount)
        groups.append({
            "name": label.removeprefix("Unclassified: "),
            "budgetName": "",
            "budgetRecords": [],
            "actualBreakdown": [{"name": name, "amount": str(value)} for name, value in sorted(breakdown.items())],
            "actualNames": sorted(actual["names"]),
            "budget": "0",
            "actual": str(actual["amount"]),
            "remaining": str(-actual["amount"]),
            "percentage": 0.0,
            "status": "Unbudgeted",
            "isActualGroup": not budgets,
            "reviewRows": list(actual["reviews"].values()),
            "matchReason": "Unbudgeted ML group",
            "matchEvidence": label,
        })

    budget_total = sum((item.estimated_amount or ZERO for item in budgets), ZERO)
    actual_total = sum((abs(item.amount) for item in actual_rows), ZERO)
    balance_total = sum((item.total_money or ZERO for item in selected_months), ZERO)
    all_actual = sum(
        (abs(item.amount) for item in DailyExpense.objects.filter(budget_month_id__in=month_ids)),
        ZERO,
    )
    totals = {
        "budget": str(budget_total), "actual": str(actual_total),
        "remaining": str(budget_total - actual_total),
        "budgetRecordCount": len(budgets), "actualRecordCount": len(actual_rows),
        "groupedActual": str(sum((Decimal(item["actual"]) for item in groups), ZERO)),
        "mainBalanceMoney": str(balance_total), "allActual": str(all_actual),
        "mainBalanceRemaining": str(balance_total - all_actual),
        "mainBalancePercentage": float(all_actual / balance_total * 100) if balance_total else 0.0,
        "percentage": float(actual_total / budget_total * 100) if budget_total else 0.0,
        "matchedCount": sum(1 for item in groups if Decimal(item["budget"]) and Decimal(item["actual"])),
        "unbudgetedCount": sum(1 for item in groups if item["status"] == "Unbudgeted"),
    }
    tabs = {
        "groups": sum(1 for item in groups if (Decimal(item["budget"]) and Decimal(item["actual"])) or item.get("isActualGroup")),
        "unspent": sum(1 for item in groups if item["status"] == "No Spending"),
        "unbudgeted": sum(1 for item in groups if item["status"] == "Unbudgeted"),
        "overspent": sum(1 for item in groups if item["status"] == "Over Budget"),
    }
    choices = {item["name"] for item in groups}
    choices.update(item.group_name for item in reviews.values() if item.group_name)
    return {
        "groups": groups, "totals": totals, "tabs": tabs,
        "budgetReviewRows": list(budget_review_rows.values()),
        "actualReviewRows": list(actual_review_rows.values()),
        "groupChoices": sorted(choices, key=str.casefold),
    }
