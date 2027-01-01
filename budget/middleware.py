"""Request-triggered delivery for the project's scheduled report emails.

The middleware runs final-month reports on the last day, monthly reports on
the 1st and 16th, and due Sub-Balance reports. Successful runs are cached for
the day; failed deliveries are retried after a short cooldown. ReportEmailLog
deduplicates messages that were successfully sent.
"""

import json
import logging

from django.core.cache import cache
from django.conf import settings
from django.utils import timezone
from django.http import HttpResponse, JsonResponse
from django.utils.cache import patch_vary_headers

logger = logging.getLogger(__name__)


def _notification_profile(request):
    from budget.models import PocketUser

    return PocketUser.objects.filter(auth_user=request.user).first() or PocketUser.objects.filter(
        email=request.user.email
    ).first()


class NotificationMiddleware:
    """Send a push after successful API writes and browser form actions."""

    _SKIP_PATHS = {
        "/api/v1/auth/login/",
        "/api/v1/auth/register/",
        "/api/v1/auth/passkeys/login/",
        "/api/v1/auth/passkeys/register/",
        "/api/v1/guest/register/",
        "/api/v1/guest/sync/",
        "/api/v1/push/register/",
        "/api/v1/push/unregister/",
        "/login/",
        "/register/",
        "/logout/",
        "/admin-login/",
    }

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        is_api_write = request.path.startswith("/api/v1/")
        successful_response = (
            200 <= response.status_code < 300
            if is_api_write
            else 300 <= response.status_code < 400
        )
        if (
            request.method != "POST"
            or request.path in self._SKIP_PATHS
            or not successful_response
            or not getattr(request.user, "is_authenticated", False)
        ):
            return response

        if is_api_write:
            try:
                payload = json.loads(response.content)
                if isinstance(payload, dict) and payload.get("ok") is False:
                    return response
            except (ValueError, TypeError):
                pass

        action = request.POST.get("action")
        if not action:
            action = request.path.rstrip("/").split("/")[-1] or "update"
        label = " ".join(action.replace("_", " ").split())
        try:
            from budget.services.push_service import send_push_to_user

            pocket = _notification_profile(request)
            if pocket is None:
                return response
            send_push_to_user(
                pocket,
                "PMMS update complete",
                f"Your {label} action completed successfully.",
                {"type": "account_action", "action": action},
            )
        except Exception:
            logger.exception("Could not send action notification.")
        return response


class PushRegistrationNotificationMiddleware:
    """Confirm sign-in once the authenticated device token is stored."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        if (
            request.method != "POST"
            or request.path != "/api/v1/push/register/"
            or response.status_code < 200
            or response.status_code >= 300
            or not getattr(request.user, "is_authenticated", False)
        ):
            return response
        try:
            from budget.services.push_service import send_push_to_user

            pocket = _notification_profile(request)
            if pocket is None:
                return response
            send_push_to_user(
                pocket,
                "Sign-in successful",
                "You are signed in to Pocket Money Management System.",
                {"type": "welcome", "username": request.user.username},
            )
        except Exception:
            logger.exception("Could not send sign-in notification.")
        return response

CACHE_KEY = "pmms_auto_emails_last_run"
CACHE_TTL = 60 * 60 * 12  # 12 hours; date-specific keys reset at midnight


class CredentialedCorsMiddleware:
    """Allow configured Flutter Web origins to use session-backed API routes."""

    allowed_methods = "GET, POST, OPTIONS"
    allowed_headers = "Accept, Content-Type, X-CSRFToken, X-Guest-Installation, X-Guest-Token"

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        origin = request.headers.get("Origin", "").rstrip("/")
        allowed = origin in settings.CORS_ALLOWED_ORIGINS

        if request.method == "OPTIONS" and allowed:
            response = HttpResponse(status=200)
        else:
            response = self.get_response(request)

        if allowed:
            response["Access-Control-Allow-Origin"] = origin
            response["Access-Control-Allow-Credentials"] = "true"
            response["Access-Control-Allow-Methods"] = self.allowed_methods
            response["Access-Control-Allow-Headers"] = self.allowed_headers
            patch_vary_headers(response, ("Origin",))
        return response


class ApiOnlyMiddleware:
    """Keep the mobile Vercel deployment limited to API and static routes."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if request.path.startswith(("/api/", "/static/", "/.well-known/")):
            return self.get_response(request)
        return JsonResponse({"error": "Not found."}, status=404)
FAILURE_RETRY_TTL = 5 * 60

# Separate cache key for the two monthly report schedules (1st / 16th).
MONTHLY_CACHE_KEY = "pmms_monthly_schedules_last_run"
SUB_BALANCE_CACHE_KEY = "pmms_sub_balance_schedules_last_run"


class AutoEmailMiddleware:
    """Run scheduled jobs daily, retrying failures after a short cooldown."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        self._maybe_run_automated_emails()
        self._maybe_run_monthly_schedules()
        self._maybe_run_sub_balance_schedules()
        return self.get_response(request)

    def _maybe_run_automated_emails(self) -> None:
        today = timezone.localdate()
        cache_key = f"{CACHE_KEY}:{today.isoformat()}"
        if cache.get(cache_key):
            return

        retry = False
        try:
            from budget.services.automated_email_service import (
                process_automated_emails,
            )

            results = process_automated_emails(today=today)
            if results["sent"]:
                logger.info("Automated emails sent: %s", results["sent"])
            retry = bool(results.get("failed"))
        except Exception:
            # Never break the request because of the email scheduler.
            logger.exception("Automated email scheduler failed")
            retry = True

        cache.set(cache_key, True, FAILURE_RETRY_TTL if retry else CACHE_TTL)

    def _maybe_run_monthly_schedules(self) -> None:
        """Run the monthly report schedules (1st / 16th).

        Fully isolated from ``_maybe_run_automated_emails``: its own cache key,
        its own try/except, and delivery deduplication handled inside
        ``process_monthly_schedules`` via ``ReportEmailLog``.
        """
        today = timezone.localdate()
        cache_key = f"{MONTHLY_CACHE_KEY}:{today.isoformat()}"
        if cache.get(cache_key):
            return

        retry = False
        try:
            from budget.services.monthly_schedule_service import (
                process_monthly_schedules,
            )

            results = process_monthly_schedules(today=today)
            if results["sent"]:
                logger.info("Monthly schedule emails sent: %s", results["sent"])
            retry = bool(results.get("failed"))
        except Exception:
            # Never break the request because of the monthly scheduler.
            logger.exception("Monthly schedule email scheduler failed")
            retry = True

        cache.set(cache_key, True, FAILURE_RETRY_TTL if retry else CACHE_TTL)

    def _maybe_run_sub_balance_schedules(self) -> None:
        """Run independent per-Sub-Balance 15-day reports once per day."""
        today = timezone.localdate()
        cache_key = f"{SUB_BALANCE_CACHE_KEY}:{today.isoformat()}"
        if cache.get(cache_key):
            return
        retry = False
        try:
            from budget.services.sub_balance_schedule_service import (
                process_sub_balance_schedules,
            )

            results = process_sub_balance_schedules(today=today)
            if results["sent"]:
                logger.info("15-day Sub Balance reports sent: %s", results["sent"])
            retry = bool(results.get("failed"))
        except Exception:
            logger.exception("15-day Sub Balance report scheduler failed")
            retry = True
        cache.set(cache_key, True, FAILURE_RETRY_TTL if retry else CACHE_TTL)
