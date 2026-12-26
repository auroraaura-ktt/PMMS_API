# Pocket Money Management System

A Django web app to track budget estimates vs actual daily spending, with deficit/surplus reports by category and monthly email summaries.

## Features

- **Total Money** — Set the total amount available for a month
- **Budget Estimates** — Create spending categories with estimated amounts (default 10-day periods + custom categories like Food, Transport, Shopping)
- **Daily Expenses** — Log actual spending each day by category
- **Category Reports** — Compare budget vs actual for each category
- **Monthly Summary** — Compare total spending against your total money (deficit/surplus)
- **Email Reports** — Send the full report to the user's email
- **How Much** — Group budget estimates and spending, review category suggestions, and optionally save confirmed examples for future AI training

## Quick Start

```bash
# 1. Create virtual environment (optional)
python -m venv venv
venv\Scripts\activate        # Windows
# source venv/bin/activate   # macOS/Linux

# 2. Install dependencies
pip install -r requirements.txt

# 3. Configure environment
copy .env.example .env       # Windows
# cp .env.example .env       # macOS/Linux
# Edit .env with your SMTP credentials for email reports

# 4. Run migrations
python manage.py migrate

# 5. Start the server
python manage.py runserver
```

Open **http://127.0.0.1:8000/** in your browser.

## Vercel Deployment

The project includes `vercel.json`, a dedicated API-only WSGI entrypoint at
`config/vercel_wsgi.py`, and the production settings profile
`config.vercel_settings`.

Set these environment variables in the Vercel project:

- `SECRET_KEY` — A strong random production secret.
- `DATABASE_URL` — A hosted PostgreSQL connection URL. SQLite is only a temporary local fallback on Vercel.
- `ALLOWED_HOSTS` — Required comma-separated API hostnames.
- `CSRF_TRUSTED_ORIGINS` — Optional comma-separated origins, for example `https://your-app.example.com`.
- `SMTP_*` — Optional email configuration.
- `PMMS_GROUPING_MODEL_PATH` — Optional path to a category-grouping model; defaults to the bundled `pmms_single_group_model_v15.joblib`.
- `PMMS_GROUPING_CONFIDENCE_THRESHOLD` — Confidence required before a model suggestion is automatically grouped; defaults to `0.50`.

Deploy from the repository root. Vercel loads the Django function declared in
`pyproject.toml`; `config/vercel_wsgi.py` selects the API-only settings before
Django starts. Vercel environment variables are required at runtime and are
not supplied by the local `.env` file.

## Usage Flow

1. **Dashboard → Setup** — Register a user (name + email) and create a monthly budget with total money
2. **Dashboard → Budget** — Set estimates for the default 10-day categories (Days 1-10, 11-20, 21-end) and add custom categories (Food, Transport, etc.) with estimates
3. **Dashboard → Daily Expenses** — Record spending each day under the correct category
4. **Reports** — Select a budget month to view deficit/surplus per category and the full month
5. **Email Report** — Click the email button on the reports page to send the report to the user

## Flutter API additions

The authenticated `/api/v1/how-much/` endpoint accepts `year`, `month`, and an optional `main_balance_id` (`all` by default). Category decisions are saved through `POST /api/v1/how-much/reviews/`; `POST /api/v1/how-much/learning/` controls the user's opt-in preference. These endpoints use the existing session-cookie and CSRF contract.

## Project Structure

```
├── config/           # Django project settings
├── budget/           # Main app (models, views, services)
│   ├── models.py     # PocketUser, BudgetMonth, BudgetCategory, DailyExpense
│   ├── services/     # Report generation & email
│   └── templates/    # (in templates/budget/)
├── templates/        # HTML templates with Tailwind CSS
├── manage.py
└── requirements.txt
```

## Email Configuration

For Gmail, use an [App Password](https://support.google.com/accounts/answer/185833):

```
SMTP_HOST=smtp.gmail.com
SMTP_PORT=587
SMTP_USER=your-email@gmail.com
SMTP_PASSWORD=your-16-char-app-password
SMTP_FROM=your-email@gmail.com
