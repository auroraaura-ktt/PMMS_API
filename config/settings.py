"""Django settings for Pocket Money Management System."""

import os
import shutil
import sys
from pathlib import Path

from dotenv import load_dotenv

load_dotenv()

BASE_DIR = Path(__file__).resolve().parent.parent

SECRET_KEY = os.getenv("SECRET_KEY", "django-insecure-change-me-in-production")

# True when the app runs inside a serverless (read-only) Vercel container.
ON_VERCEL = bool(os.getenv("VERCEL") or os.getenv("VERCEL_ENV"))

DEBUG = os.getenv("DEBUG", "False" if ON_VERCEL else "True").lower() in ("true", "1", "yes")

ALLOWED_HOSTS = [
    host.strip().replace("https://", "").replace("http://", "").rstrip("/")
    for host in os.getenv("ALLOWED_HOSTS", "localhost,127.0.0.1,10.0.2.2").split(",")
    if host.strip()
]

if ON_VERCEL:
    ALLOWED_HOSTS.append(".vercel.app")

# WebAuthn relying-party identity for Android Credential Manager passkeys.
WEBAUTHN_RP_ID = os.getenv("WEBAUTHN_RP_ID", "pmms-api-w6at.vercel.app")
WEBAUTHN_RP_NAME = os.getenv("WEBAUTHN_RP_NAME", "Pocket Money Management System")
WEBAUTHN_ORIGIN = os.getenv("WEBAUTHN_ORIGIN", f"https://{WEBAUTHN_RP_ID}")
ANDROID_PACKAGE_NAME = os.getenv("ANDROID_PACKAGE_NAME", "com.example.flutter_application_1")
_default_webauthn_android_sha256 = [
    # Stable developer debug key used by current builds.
    "67:9C:1F:C0:BA:4A:76:A2:AA:CF:13:4D:FA:78:42:B7:93:3D:51:F8:10:2B:5A:EA:8C:EE:AE:AC:E3:49:46:33",
    # Previous release APK was signed by an isolated build key. Keep it
    # accepted so existing installs can register passkeys and update in place.
    "4F:4D:6F:8F:17:FB:F4:BB:13:30:61:CC:7E:4E:6E:21:E9:FA:D6:20:ED:AF:F3:C9:5E:DB:69:2B:B2:57:1D:7D",
]
_configured_webauthn_android_sha256 = [
    item.strip().upper()
    for item in os.getenv("WEBAUTHN_ANDROID_SHA256", "").split(",")
    if item.strip()
]
WEBAUTHN_ANDROID_SHA256 = list(
    dict.fromkeys(
        [*_default_webauthn_android_sha256, *_configured_webauthn_android_sha256]
    )
)

_local_flutter_origins = [
    "http://127.0.0.1:8082",
    "http://127.0.0.1:8083",
    "http://127.0.0.1:8084",
    "http://localhost:8082",
    "http://localhost:8083",
    "http://localhost:8084",
]

CORS_ALLOWED_ORIGINS = [
    origin.strip().rstrip("/")
    for origin in os.getenv(
        "CORS_ALLOWED_ORIGINS", ",".join(_local_flutter_origins)
    ).split(",")
    if origin.strip()
]

CSRF_TRUSTED_ORIGINS = [
    origin.strip()
    for origin in os.getenv("CSRF_TRUSTED_ORIGINS", "").split(",")
    if origin.strip()
]
CSRF_TRUSTED_ORIGINS.extend(
    origin for origin in CORS_ALLOWED_ORIGINS
    if origin not in CSRF_TRUSTED_ORIGINS
)

if ON_VERCEL:
    CSRF_TRUSTED_ORIGINS.append("https://*.vercel.app")
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
    USE_X_FORWARDED_HOST = True


INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "budget",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "budget.middleware.CredentialedCorsMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "budget.middleware.AutoEmailMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",

    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "budget.middleware.NotificationMiddleware",
    "budget.middleware.PushRegistrationNotificationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

# Flutter Web is hosted on a different origin during local development and
# uses Django's session and CSRF cookies. Cross-site cookies must be Secure.
if ON_VERCEL:
    SESSION_COOKIE_SAMESITE = "None"
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SAMESITE = "None"
    CSRF_COOKIE_SECURE = True

ROOT_URLCONF = "config.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [BASE_DIR / "templates"],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "config.wsgi.application"

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------
# On Vercel the deployment bundle (/var/task) is READ-ONLY, so a SQLite file
# living next to the code can never be written to ("attempt to write a readonly
# database").  For any real deployment set DATABASE_URL to a hosted Postgres
# instance (Vercel Postgres, Neon, Supabase, Railway...).
#
# If DATABASE_URL is not set while running on Vercel we fall back to copying the
# bundled SQLite file into /tmp (the only writable location).  That keeps the
# site functional, but /tmp is ephemeral: data is lost when the lambda is
# recycled.  It is a stop-gap only.

if "test" in sys.argv:
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": BASE_DIR / "test_db.sqlite3",
            "OPTIONS": {"timeout": 20},
        }
    }
else:
    DATABASE_URL = os.getenv("DATABASE_URL", "").strip()

    if DATABASE_URL:
        import dj_database_url

        DATABASES = {
            "default": dj_database_url.parse(
                DATABASE_URL,
                conn_max_age=0,
                ssl_require=os.getenv("DATABASE_SSL_REQUIRE", "True").lower()
                in ("true", "1", "yes"),
            )
        }
    else:
        SQLITE_PATH = BASE_DIR / "db.sqlite3"

        if ON_VERCEL:
            # /tmp is the only writable path in the serverless runtime.
            TMP_SQLITE_PATH = Path("/tmp") / "db.sqlite3"
            if not TMP_SQLITE_PATH.exists():
                try:
                    if SQLITE_PATH.exists():
                        shutil.copy(SQLITE_PATH, TMP_SQLITE_PATH)
                    else:
                        TMP_SQLITE_PATH.touch()
                except OSError:
                    pass
            SQLITE_PATH = TMP_SQLITE_PATH

        DATABASES = {
            "default": {
                "ENGINE": "django.db.backends.sqlite3",
                "NAME": SQLITE_PATH,
                "OPTIONS": {"timeout": 20},
            }
        }


AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator"},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

# Where @login_required sends anonymous users (our custom login page).
LOGIN_URL = "/login/"
LOGIN_REDIRECT_URL = "/dashboard/"

LANGUAGE_CODE = "en-us"
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

STATIC_URL = "/static/"
STATICFILES_DIRS = [BASE_DIR / "static"]
STATIC_ROOT = BASE_DIR / "staticfiles"
STORAGES = {
    "default": {
        "BACKEND": "django.core.files.storage.FileSystemStorage",
    },
    "staticfiles": {
        "BACKEND": "whitenoise.storage.CompressedStaticFilesStorage",
    },
}

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# Email settings
EMAIL_BACKEND = "django.core.mail.backends.smtp.EmailBackend"
EMAIL_HOST = os.getenv("SMTP_HOST", "smtp.gmail.com")
EMAIL_PORT = int(os.getenv("SMTP_PORT", "587"))
EMAIL_HOST_USER = os.getenv("SMTP_USER", "")
EMAIL_HOST_PASSWORD = os.getenv("SMTP_PASSWORD", "").strip()
if EMAIL_HOST.lower() == "smtp.gmail.com":
    EMAIL_HOST_PASSWORD = "".join(EMAIL_HOST_PASSWORD.split())
EMAIL_USE_TLS = True
DEFAULT_FROM_EMAIL = os.getenv("SMTP_FROM", EMAIL_HOST_USER)
EMAIL_FROM_NAME = "Pocket Money Management System"

MONTH_NAMES = [
    "",
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
]

_grouping_model_path = Path(
    os.getenv("PMMS_GROUPING_MODEL_PATH", str(BASE_DIR / "pmms_single_group_model_v15.joblib"))
)
PMMS_GROUPING_MODEL_PATH = (
    _grouping_model_path
    if _grouping_model_path.is_absolute()
    else BASE_DIR / _grouping_model_path
)
PMMS_GROUPING_CONFIDENCE_THRESHOLD = float(
    os.getenv("PMMS_GROUPING_CONFIDENCE_THRESHOLD", "0.50")
)
