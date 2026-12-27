import base64

from django.contrib.auth.models import User
from django.test import Client, TestCase

from budget.models import PasskeyCredential, PasskeyRegistrationChallenge, PocketUser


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

    def test_passkey_registration_options_create_a_fresh_challenge(self):
        self.client.force_login(self.user)
        encoded_credential_id = base64.urlsafe_b64encode(
            b"existing-credential"
        ).decode().rstrip("=")
        PasskeyCredential.objects.create(
            user=self.user,
            credential_id=encoded_credential_id,
            public_key=b"test-public-key",
        )

        first = self.client.get(
            "/api/v1/auth/passkeys/register/options/",
            secure=True,
            HTTP_HOST="testserver",
        )
        self.assertEqual(first.status_code, 200, first.content.decode())
        first_options = first.json()
        self.assertEqual(first_options["rp"]["id"], "pmms-api-w6at.vercel.app")
        self.assertTrue(first_options["challenge"])
        self.assertEqual(first_options["authenticatorSelection"]["residentKey"], "required")
        self.assertEqual(
            first_options["excludeCredentials"][0]["id"],
            base64.urlsafe_b64encode(b"existing-credential").decode().rstrip("="),
        )

        first_record = PasskeyRegistrationChallenge.objects.get(user=self.user)
        second = self.client.get(
            "/api/v1/auth/passkeys/register/options/",
            secure=True,
            HTTP_HOST="testserver",
        )
        self.assertEqual(second.status_code, 200, second.content.decode())
        self.assertNotEqual(second.json()["challenge"], first_options["challenge"])
        self.assertEqual(PasskeyRegistrationChallenge.objects.count(), 1)
        self.assertNotEqual(
            PasskeyRegistrationChallenge.objects.get(user=self.user).challenge,
            first_record.challenge,
        )

    def test_asset_links_accept_current_and_previous_release_signing_keys(self):
        response = self.client.get("/.well-known/assetlinks.json")

        self.assertEqual(response.status_code, 200)
        fingerprints = response.json()[0]["target"]["sha256_cert_fingerprints"]
        self.assertIn(
            "67:9C:1F:C0:BA:4A:76:A2:AA:CF:13:4D:FA:78:42:B7:93:3D:51:F8:10:2B:5A:EA:8C:EE:AE:AC:E3:49:46:33",
            fingerprints,
        )
        self.assertIn(
            "4F:4D:6F:8F:17:FB:F4:BB:13:30:61:CC:7E:4E:6E:21:E9:FA:D6:20:ED:AF:F3:C9:5E:DB:69:2B:B2:57:1D:7D",
            fingerprints,
        )

