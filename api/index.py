import os
import sys
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.vercel_settings")

try:
    from django.core.wsgi import get_wsgi_application

    application = get_wsgi_application()
except Exception:
    # Vercel records stdout/stderr in function logs. Keep the HTTP response
    # generic, while preserving the startup traceback there for diagnosis.
    import logging

    logging.getLogger(__name__).exception("Django API startup failed")
    raise
