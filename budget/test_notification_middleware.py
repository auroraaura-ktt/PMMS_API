import json
from types import SimpleNamespace
from unittest.mock import patch

from django.http import HttpResponse
from django.test import RequestFactory, SimpleTestCase

from budget.middleware import NotificationMiddleware


class NotificationMiddlewareTests(SimpleTestCase):
    def setUp(self):
        self.factory = RequestFactory()
        self.user = SimpleNamespace(
            is_authenticated=True,
            username="tester",
            email="tester@example.com",
        )
        self.profile = SimpleNamespace(pk=7)

    def _call_middleware(self, path, *, data=None, status=200, content=None):
        request = self.factory.post(path, data=data or {})
        request.user = self.user
        response_content = content
        if response_content is None:
            response_content = json.dumps({"ok": True})
        middleware = NotificationMiddleware(
            lambda _request: HttpResponse(response_content, status=status)
        )
        return middleware(request)

    @patch("budget.services.push_service.send_push_to_user", return_value=1)
    @patch("budget.middleware._notification_profile")
    def test_successful_api_action_families_send_push(self, profile_lookup, send_push):
        profile_lookup.return_value = self.profile
        api_actions = (
            ("/api/v1/profile/password/", {"action": "change_password"}),
            ("/api/v1/dashboard/actions/", {"action": "create_balance"}),
            ("/api/v1/main-balances/12/actions/", {"action": "edit"}),
            ("/api/v1/main-balances/12/report/actions/", {"action": "email"}),
            ("/api/v1/sub-balances/34/actions/", {"action": "add_transaction"}),
            ("/api/v1/admin/users/actions/", {"action": "toggle_active"}),
        )

        for path, data in api_actions:
            with self.subTest(path=path):
                send_push.reset_mock()
                self._call_middleware(path, data=data)
                send_push.assert_called_once()
                self.assertEqual(send_push.call_args.args[0], self.profile)
                self.assertEqual(send_push.call_args.args[3]["action"], data["action"])

    @patch("budget.services.push_service.send_push_to_user", return_value=1)
    @patch("budget.middleware._notification_profile")
    def test_successful_browser_form_redirect_sends_push(self, profile_lookup, send_push):
        profile_lookup.return_value = self.profile

        self._call_middleware("/input-balances/12/delete/", status=302)

        send_push.assert_called_once()
        self.assertEqual(send_push.call_args.args[3]["action"], "delete")

    @patch("budget.services.push_service.send_push_to_user")
    @patch("budget.middleware._notification_profile")
    def test_failed_actions_and_auth_routes_do_not_send_push(self, profile_lookup, send_push):
        profile_lookup.return_value = self.profile
        cases = (
            ("/api/v1/dashboard/actions/", 400, {"ok": False}),
            ("/api/v1/main-balances/12/report/actions/", 200, {"ok": False}),
            ("/input-balances/12/delete/", 200, {"ok": True}),
            ("/api/v1/auth/login/", 200, {"ok": True}),
            ("/api/v1/push/register/", 200, {"ok": True}),
            ("/logout/", 302, {"ok": True}),
        )

        for path, status, payload in cases:
            with self.subTest(path=path):
                send_push.reset_mock()
                self._call_middleware(
                    path,
                    status=status,
                    content=json.dumps(payload),
                )
                send_push.assert_not_called()
