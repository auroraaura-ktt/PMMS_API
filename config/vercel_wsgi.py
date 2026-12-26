"""WSGI entrypoint dedicated to the Vercel mobile API deployment."""

import os

# This deployment is the API-only project. Do not inherit the website settings
# from Vercel's Django discovery or a project-level environment override.
os.environ["DJANGO_SETTINGS_MODULE"] = "config.vercel_settings"

from django.core.wsgi import get_wsgi_application

application = get_wsgi_application()
