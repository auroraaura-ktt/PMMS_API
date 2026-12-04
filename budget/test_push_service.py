import json
import os
import sys
from types import ModuleType, SimpleNamespace
from unittest.mock import MagicMock, patch

from django.test import SimpleTestCase

from budget.services.push_service import _firebase_app, send_push_to_user


class PushServiceTests(SimpleTestCase):
    def test_send_uses_registered_firebase_installation_id(self):
        app = object()
        notification = object()
        message = object()
        messaging = SimpleNamespace(
            Message=MagicMock(return_value=message),
            Notification=MagicMock(return_value=notification),
            send=MagicMock(),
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

        message_args = messaging.Message.call_args.kwargs
        self.assertEqual(sent, 1)
        self.assertEqual(message_args["fid"], "registered-token")
        self.assertNotIn("token", message_args)
        self.assertEqual(message_args["notification"], notification)
        self.assertEqual(message_args["data"], {"kind": "test"})
        messaging.send.assert_called_once_with(message, app=app)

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
