from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


def ensure_passkey_credential_table(apps, schema_editor):
    """Adopt an existing credential table, or create it on a fresh database.

    An older local passkey setup created this table before its migration was
    recorded. Preserve those credentials and add only columns absent from the
    current model.
    """
    from budget.models import PasskeyCredential

    connection = schema_editor.connection
    table = PasskeyCredential._meta.db_table
    with connection.cursor() as cursor:
        existing_tables = connection.introspection.table_names(cursor)
        if table not in existing_tables:
            schema_editor.create_model(PasskeyCredential)
            return
        existing_columns = {
            column.name
            for column in connection.introspection.get_table_description(cursor, table)
        }

    for field in PasskeyCredential._meta.local_fields:
        if field.column not in existing_columns:
            schema_editor.add_field(PasskeyCredential, field)


class Migration(migrations.Migration):
    dependencies = [
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
        ("budget", "0020_pushdevice"),
    ]

    operations = [
        migrations.SeparateDatabaseAndState(
            database_operations=[
                migrations.RunPython(
                    ensure_passkey_credential_table,
                    migrations.RunPython.noop,
                ),
            ],
            state_operations=[
                migrations.CreateModel(
                    name="PasskeyCredential",
                    fields=[
                        ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                        ("credential_id", models.CharField(max_length=1024, unique=True)),
                        ("public_key", models.BinaryField()),
                        ("sign_count", models.PositiveBigIntegerField(default=0)),
                        ("name", models.CharField(default="Passkey", max_length=100)),
                        ("transports", models.JSONField(blank=True, default=list)),
                        ("created_at", models.DateTimeField(auto_now_add=True)),
                        ("user", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="passkey_credentials", to=settings.AUTH_USER_MODEL)),
                    ],
                    options={"ordering": ["created_at"]},
                ),
            ],
        ),
        migrations.CreateModel(
            name="PasskeyRegistrationChallenge",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("challenge", models.CharField(max_length=128)),
                ("expires_at", models.DateTimeField()),
                ("user", models.OneToOneField(on_delete=django.db.models.deletion.CASCADE, related_name="passkey_registration_challenge", to=settings.AUTH_USER_MODEL)),
            ],
        ),
    ]
