from django.contrib.auth.models import User
from django.test import Client, TestCase

from budget.models import PocketUser


class MobileApiAuthenticationTests(TestCase):
    def setUp(self):
        self.client = Client(enforce_csrf_checks=True)
        self.user = User.objects.create_user(
            username="mobile-login-user",
            email="mobile-login@example.com",
            password="Secure-test-pass-123!",
        )
        PocketUser.objects.create(
            name="Mobile Login User",
            email=self.user.email,
            auth_user=self.user,
        )

    def _seed_csrf(self):
        response = self.client.get(
            "/api/v1/csrf/", secure=True, HTTP_HOST="testserver"
        )
        self.assertEqual(response.status_code, 200)
        return response.json()["csrfToken"]

    def test_login_accepts_csrf_form_post_and_creates_a_session(self):
        token = self._seed_csrf()

        response = self.client.post(
            "/api/v1/auth/login/",
            {"username": self.user.username, "password": "Secure-test-pass-123!"},
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=token,
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["user"]["name"], "Mobile Login User")
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.user.pk))

    def test_invalid_credentials_return_a_client_error(self):
        token = self._seed_csrf()

        response = self.client.post(
            "/api/v1/auth/login/",
            {"username": self.user.username, "password": "incorrect"},
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
            HTTP_X_CSRFTOKEN=token,
        )

        self.assertEqual(response.status_code, 400)
        self.assertIn("Invalid username or password", response.json()["error"])

    def test_login_requires_the_csrf_token(self):
        response = self.client.post(
            "/api/v1/auth/login/",
            {"username": self.user.username, "password": "Secure-test-pass-123!"},
            secure=True,
            HTTP_HOST="testserver",
            HTTP_REFERER="https://testserver/",
        )

        self.assertEqual(response.status_code, 403)

