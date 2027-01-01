from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("budget", "0023_guestinstallation_guestprofile_guesttransaction_and_more"),
    ]

    operations = [
        migrations.AddField(
            model_name="guestprofile",
            name="sync_period_days",
            field=models.PositiveSmallIntegerField(default=5),
        ),
    ]
