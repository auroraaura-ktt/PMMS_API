from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    dependencies = [("budget", "0021_passkeycredential")]

    operations = [
        migrations.AddField(
            model_name="pocketuser",
            name="ai_learning_enabled",
            field=models.BooleanField(default=False),
        ),
        migrations.CreateModel(
            name="CategoryGroupReview",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("side", models.CharField(choices=[("budget", "Budget"), ("actual", "Actual")], default="actual", max_length=10)),
                ("category_name", models.CharField(max_length=100)),
                ("decision", models.CharField(choices=[("approved", "Approved"), ("rejected", "Rejected"), ("manual", "Manual")], max_length=12)),
                ("group_name", models.CharField(blank=True, max_length=100)),
                ("feedback_text", models.CharField(blank=True, max_length=255)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                ("user", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="category_group_reviews", to="budget.pocketuser")),
            ],
            options={
                "constraints": [
                    models.UniqueConstraint(fields=("user", "side", "category_name"), name="uq_user_side_category_group_review"),
                ],
            },
        ),
        migrations.CreateModel(
            name="CategoryGroupFeedback",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("side", models.CharField(choices=[("budget", "Budget"), ("actual", "Actual")], max_length=10)),
                ("category_name", models.CharField(max_length=100)),
                ("group_name", models.CharField(max_length=100)),
                ("confirmed_text", models.CharField(blank=True, max_length=255)),
                ("created_at", models.DateTimeField(auto_now_add=True)),
                ("user", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="category_group_feedback", to="budget.pocketuser")),
            ],
        ),
        migrations.AddIndex(
            model_name="categorygroupfeedback",
            index=models.Index(fields=["created_at"], name="budget_cate_created_f6c10f_idx"),
        ),
    ]
