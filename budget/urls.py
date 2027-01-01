"""URL routes for the budget app."""

from django.urls import path

from budget import views
from budget import api
from budget import guest_api

app_name = "budget"

urlpatterns = [
    path(".well-known/assetlinks.json", api.assetlinks_json, name="assetlinks_json"),
    path("api/v1/csrf/", api.csrf, name="api_csrf"),
    path("api/v1/guest/register/", guest_api.guest_register, name="api_guest_register"),
    path("api/v1/guest/sync/", guest_api.guest_sync, name="api_guest_sync"),
    path("api/v1/guest/profiles/", guest_api.guest_profiles, name="api_guest_profiles"),
    path("api/v1/guest/profiles/<str:profile_uuid>/detail/", guest_api.guest_profile_detail, name="api_guest_profile_detail"),
    path("api/v1/guest/profiles/<str:profile_uuid>/entries/", guest_api.guest_profile_entry_action, name="api_guest_profile_entry_action"),
    path("api/v1/guest/profiles/<str:profile_uuid>/delete/", guest_api.guest_profile_delete, name="api_guest_profile_delete"),
    path("api/v1/guest/import/preview/", guest_api.guest_import_preview, name="api_guest_import_preview"),
    path("api/v1/guest/import/", guest_api.guest_import, name="api_guest_import"),
    path("api/v1/auth/login/", api.login_api, name="api_login"),
    path("api/v1/auth/register/", api.register_api, name="api_register"),
    path("api/v1/auth/logout/", api.logout_api, name="api_logout"),
    path("api/v1/auth/me/", api.me, name="api_me"),
    path("api/v1/auth/passkeys/", api.passkeys, name="api_passkeys"),
    path("api/v1/auth/passkeys/login/options/", api.passkey_authentication_options, name="api_passkey_authentication_options"),
    path("api/v1/auth/passkeys/login/", api.passkey_authenticate, name="api_passkey_authenticate"),
    path("api/v1/auth/passkeys/register/options/", api.passkey_registration_options, name="api_passkey_registration_options"),
    path("api/v1/auth/passkeys/register/", api.passkey_register, name="api_passkey_register"),
    path("api/v1/auth/passkeys/<int:credential_pk>/delete/", api.passkey_delete, name="api_passkey_delete"),
    path("api/v1/push/register/", api.push_register, name="api_push_register"),
    path("api/v1/push/unregister/", api.push_unregister, name="api_push_unregister"),
    path("api/v1/profile/password/", api.password_action, name="api_password"),
    path("api/v1/dashboard/", api.dashboard, name="api_dashboard"),
    path("api/v1/dashboard/actions/", api.dashboard_action, name="api_dashboard_action"),
    path("api/v1/how-much/", api.how_much, name="api_how_much"),
    path("api/v1/how-much/reviews/", api.category_group_review_action, name="api_category_group_review"),
    path("api/v1/how-much/learning/", api.ai_learning_action, name="api_ai_learning"),
    path("api/v1/main-balances/<int:month_id>/", api.month_detail, name="api_month_detail"),
    path("api/v1/main-balances/<int:month_id>/actions/", api.main_balance_action, name="api_main_balance_action"),
    path("api/v1/main-balances/<int:month_id>/report/", api.report, name="api_report"),
    path("api/v1/main-balances/<int:month_id>/report/actions/", api.report_action, name="api_report_action"),
    path("api/v1/sub-balances/<int:sub_balance_id>/", api.sub_balance_detail, name="api_sub_balance_detail"),
    path("api/v1/sub-balances/<int:sub_balance_id>/actions/", api.sub_balance_action, name="api_sub_balance_action"),
    path("api/v1/admin/dashboard/", api.admin_dashboard, name="api_admin_dashboard"),
    path("api/v1/admin/users/", api.admin_users, name="api_admin_users"),
    path("api/v1/admin/users/actions/", api.admin_users_action, name="api_admin_users_action"),
    path("", views.home, name="home"),
    path("dashboard/", views.dashboard, name="dashboard"),
    path("reports/", views.reports, name="reports"),
    path("audit-history/", views.audit_history, name="audit_history"),
    path(
        "audit-history/all/",
        views.admin_audit_history,
        name="admin_audit_history",
    ),
    path(
        "main-balances/<int:month_id>/",
        views.main_balance_detail,
        name="main_balance_detail",
    ),
    path(
        "main-balances/<int:month_id>/edit/",
        views.edit_main_balance,
        name="edit_main_balance",
    ),
    path(
        "main-balances/<int:month_id>/delete/",
        views.delete_main_balance,
        name="delete_main_balance",
    ),
    path(
        "main-balances/<int:month_id>/inputs/add/",
        views.create_input_balance,
        name="create_input_balance",
    ),
    path(
        "input-balances/<int:input_balance_id>/edit/",
        views.edit_input_balance,
        name="edit_input_balance",
    ),
    path(
        "input-balances/<int:input_balance_id>/delete/",
        views.delete_input_balance,
        name="delete_input_balance",
    ),
    path(
        "main-balances/<int:month_id>/sub-balances/add/",
        views.create_sub_balance,
        name="create_sub_balance",
    ),
    path(
        "sub-balances/<int:sub_balance_id>/",
        views.sub_balance_detail,
        name="sub_balance_detail",
    ),
    path(
        "sub-balances/<int:sub_balance_id>/edit/",
        views.edit_sub_balance,
        name="edit_sub_balance",
    ),
    path(
        "sub-balances/<int:sub_balance_id>/allocations/add/",
        views.create_sub_balance_allocation,
        name="create_sub_balance_allocation",
    ),
    path(
        "sub-balance-allocations/<int:allocation_id>/edit/",
        views.edit_sub_balance_allocation,
        name="edit_sub_balance_allocation",
    ),
    path(
        "sub-balance-allocations/<int:allocation_id>/delete/",
        views.delete_sub_balance_allocation,
        name="delete_sub_balance_allocation",
    ),
    path(
        "sub-balances/<int:sub_balance_id>/delete/",
        views.delete_sub_balance,
        name="delete_sub_balance",
    ),
    path(
        "sub-balances/<int:sub_balance_id>/finish/",
        views.finish_sub_balance,
        name="finish_sub_balance",
    ),
    path("register/", views.register_view, name="register"),
    path("login/", views.login_view, name="login"),
    path("admin-login/", views.admin_login_view, name="admin_login"),
    path("admin-dashboard/", views.admin_dashboard, name="admin_dashboard"),
    path("admin-users/", views.admin_users, name="admin_users"),
    path("change-password/", views.change_password_view, name="change_password"),
    path("logout/", views.logout_view, name="logout"),
    path(
        "api/categories/<int:month_id>/",
        views.categories_for_month,
        name="categories_for_month",
    ),
]
