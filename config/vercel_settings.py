"""Settings for the serverless Vercel deployment.

Keep the site's shared database, authentication, and API configuration, while
avoiding request-triggered scheduled jobs in serverless function instances.
"""

from .settings import *  # noqa: F403


DEBUG = False
MIDDLEWARE = [
    middleware
    for middleware in MIDDLEWARE  # noqa: F405
    if middleware != "budget.middleware.AutoEmailMiddleware"
]
