"""WSGI entrypoint dedicated to the Vercel mobile API deployment."""

import os

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.vercel_settings")

from django.core.wsgi import get_wsgi_application

application = get_wsgi_application()
