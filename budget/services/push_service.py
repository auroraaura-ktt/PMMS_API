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
        logger.warning("Push notification skipped: recipient has no saved profile.")
        return 0

    try:
        app = _firebase_app()
    except Exception:
        logger.exception("Could not initialize Firebase; push notification skipped.")
        return 0
    if app is None:
        logger.warning("FCM credentials are not configured; push notification skipped.")
        return 0

    try:
        from firebase_admin import messaging
    except ImportError:
        logger.warning("firebase-admin is not installed; push notification skipped.")
        return 0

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
        logger.info(
            "Push notification skipped: no active device tokens for profile %s.",
            user.pk,
        )
        return 0

    try:
        payload = messaging.MulticastMessage(
            tokens=tokens,
            notification=messaging.Notification(title=title, body=body),
            data={key: str(value) for key, value in (data or {}).items()},
        )
        response = messaging.send_each_for_multicast(payload, app=app)
    except Exception:
        logger.exception("Failed to send FCM notification batch.")
        return 0

    for token, result in zip(tokens, response.responses):
        if result.success:
            continue
        error = result.exception
        if isinstance(error, messaging.UnregisteredError):
            PushDevice.objects.filter(token=token).update(is_active=False)
        else:
            logger.warning("FCM notification failed for a device: %s", error)
    logger.info(
        "FCM notification delivery complete for profile %s: %s/%s accepted.",
        user.pk,
        response.success_count,
        len(tokens),
    )
    return response.success_count
