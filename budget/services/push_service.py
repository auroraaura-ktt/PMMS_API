import json
import logging
import os

from budget.models import PushDevice

logger = logging.getLogger(__name__)


def _firebase_app():
    try:
        import firebase_admin
        from firebase_admin import credentials
    except ImportError:
        logger.warning("firebase-admin is not installed; push notification skipped.")
        return None

    if firebase_admin._apps:
        return firebase_admin.get_app()

    service_account_json = os.getenv("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
    if service_account_json:
        return firebase_admin.initialize_app(
            credentials.Certificate(json.loads(service_account_json))
        )

    credentials_path = os.getenv("FIREBASE_CREDENTIALS_FILE", "").strip()
    if not credentials_path:
        return None
    return firebase_admin.initialize_app(
        credentials.Certificate(credentials_path)
    )


def send_push_to_user(
    user,
    title: str,
    body: str,
    data: dict | None = None,
) -> int:
    if not getattr(user, "pk", None):
        return 0

    app = _firebase_app()
    if app is None:
        logger.warning("FCM credentials are not configured; push notification skipped.")
        return 0

    from firebase_admin import messaging

    devices = PushDevice.objects.filter(user=user, is_active=True)
    tokens = list(devices.values_list("token", flat=True))
    if not tokens and getattr(user, "auth_user", None) is not None:
        pocket = getattr(user.auth_user, "pocket_user_profile", None)
        if pocket is not None:
            tokens = list(
                PushDevice.objects.filter(user=pocket, is_active=True)
                .values_list("token", flat=True)
            )
    if not tokens:
        return 0

    sent = 0
    for token in tokens:
        try:
            message = messaging.Message(
                fid=token,
                notification=messaging.Notification(title=title, body=body),
                data={key: str(value) for key, value in (data or {}).items()},
            )
            messaging.send(message, app=app)
            sent += 1
        except messaging.UnregisteredError:
            PushDevice.objects.filter(token=token).update(is_active=False)
        except Exception:
            logger.exception("Failed to send FCM notification.")
    return sent
