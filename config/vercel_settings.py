"""Settings for the serverless Vercel deployment.

Keep the site's shared database, authentication, and API configuration, while
avoiding request-triggered scheduled jobs in serverless function instances.
"""

import os

from django.core.exceptions import ImproperlyConfigured


_secret_key = os.getenv("SECRET_KEY", "").strip()
_database_url = os.getenv("DATABASE_URL", "").strip()
_allowed_hosts = [
    host.strip()
    for host in os.getenv("ALLOWED_HOSTS", "").split(",")
    if host.strip()
]

if len(_secret_key) < 50 or len(set(_secret_key)) < 5:
    raise ImproperlyConfigured(
        "Vercel requires a strong SECRET_KEY with at least 50 characters."
    )
if not _database_url.startswith(("postgres://", "postgresql://")):
    raise ImproperlyConfigured(
        "Vercel requires DATABASE_URL to point to a durable PostgreSQL database."
    )
if not _allowed_hosts or "*" in _allowed_hosts:
    raise ImproperlyConfigured(
        "Vercel requires an explicit ALLOWED_HOSTS list without wildcards."
    )

from .settings import *  # noqa: F403


DEBUG = False
SECURE_SSL_REDIRECT = True
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
SECURE_HSTS_SECONDS = int(os.getenv("SECURE_HSTS_SECONDS", "0"))
MIDDLEWARE = [
    middleware
    for middleware in MIDDLEWARE  # noqa: F405
    if middleware != "budget.middleware.AutoEmailMiddleware"
] + ["budget.middleware.ApiOnlyMiddleware"]
