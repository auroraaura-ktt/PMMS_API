import json
import os
import sys
from types import ModuleType, SimpleNamespace
from unittest.mock import MagicMock, patch

from django.test import SimpleTestCase

from budget.services.push_service import _firebase_app, send_push_to_user


class PushServiceTests(SimpleTestCase):
    def test_send_uses_registered_token_and_multicast_payload(self):
        app = object()
        notification = object()
        payload = object()
        response = SimpleNamespace(
            success_count=1,
            responses=[SimpleNamespace(success=True, exception=None)],
        )
        messaging = SimpleNamespace(
            MulticastMessage=MagicMock(return_value=payload),
            Notification=MagicMock(return_value=notification),
            send_each_for_multicast=MagicMock(return_value=response),
            UnregisteredError=type("UnregisteredError", (Exception,), {}),
        )
        firebase_admin = ModuleType("firebase_admin")
        firebase_admin.messaging = messaging

        device_manager = MagicMock()
        device_manager.filter.return_value.values_list.return_value = [
            "registered-token"
        ]
        device_model = SimpleNamespace(objects=device_manager)
        user = SimpleNamespace(pk=1, auth_user=None)

        with (
            patch("budget.services.push_service.PushDevice", device_model),
            patch("budget.services.push_service._firebase_app", return_value=app),
            patch.dict(sys.modules, {"firebase_admin": firebase_admin}),
        ):
            sent = send_push_to_user(user, "Title", "Body", {"kind": "test"})

        message_args = messaging.MulticastMessage.call_args.kwargs
        self.assertEqual(sent, 1)
        self.assertEqual(message_args["tokens"], ["registered-token"])
        self.assertEqual(message_args["notification"], notification)
        self.assertEqual(message_args["data"], {"kind": "test"})
        messaging.send_each_for_multicast.assert_called_once_with(payload, app=app)

    def test_send_deactivates_unregistered_tokens(self):
        app = object()
        unregistered_error_type = type("UnregisteredError", (Exception,), {})
        unregistered_error = unregistered_error_type()
        messaging = SimpleNamespace(
            MulticastMessage=MagicMock(return_value=object()),
            Notification=MagicMock(return_value=object()),
            send_each_for_multicast=MagicMock(
                return_value=SimpleNamespace(
                    success_count=0,
                    responses=[SimpleNamespace(success=False, exception=unregistered_error)],
                )
            ),
            UnregisteredError=unregistered_error_type,
        )
        device_manager = MagicMock()
        device_manager.filter.return_value.values_list.return_value = ["expired-token"]
        device_model = SimpleNamespace(objects=device_manager)
        user = SimpleNamespace(pk=1, auth_user=None)

        with (
            patch("budget.services.push_service.PushDevice", device_model),
            patch("budget.services.push_service._firebase_app", return_value=app),
            patch.dict(sys.modules, {"firebase_admin": SimpleNamespace(messaging=messaging)}),
        ):
            sent = send_push_to_user(user, "Title", "Body")

        self.assertEqual(sent, 0)
        device_manager.filter.assert_any_call(token="expired-token")
        device_manager.filter.return_value.update.assert_called_once_with(is_active=False)

    def test_firebase_app_accepts_service_account_json_from_environment(self):
        app = object()
        credential = object()
        service_account = {"project_id": "pmms-test"}
        firebase_admin = ModuleType("firebase_admin")
        firebase_admin._apps = {}
        firebase_admin.get_app = MagicMock()
        firebase_admin.initialize_app = MagicMock(return_value=app)
        certificate = MagicMock(return_value=credential)
        firebase_admin.credentials = SimpleNamespace(Certificate=certificate)

        with (
            patch.dict(
                os.environ,
                {"FIREBASE_SERVICE_ACCOUNT_JSON": json.dumps(service_account)},
                clear=False,
            ),
            patch.dict(sys.modules, {"firebase_admin": firebase_admin}),
        ):
            result = _firebase_app()

        self.assertIs(result, app)
        certificate.assert_called_once_with(service_account)
        firebase_admin.initialize_app.assert_called_once_with(credential)
