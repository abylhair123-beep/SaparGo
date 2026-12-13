# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**Sapar / SaparGo** — a marketplace of package tours sold by Kazakh travel agencies. Monorepo with two parts:

- **Flutter client** (`lib/`, `pubspec.yaml`) — Web, Android, iOS from one codebase.
- **FastAPI backend** (`backend/`) — REST API on SQLAlchemy 2.0, SQLite by default, PostgreSQL in Docker/prod.

`TASKS.md` is the living roadmap/issue tracker (priority-ordered, in Russian). Check it for current goals and known gaps before large changes.

## Commands

### Flutter client

```bash
flutter pub get
flutter run                 # device picker
flutter run -d chrome       # Web
flutter analyze             # lint — must be clean before committing
flutter test                # all tests
flutter test test/foo_test.dart              # single file
flutter test --plain-name "name substring"   # single test by name
```

Lint rules are stricter than default (`analysis_options.yaml` enforces `prefer_const_constructors` / `prefer_const_literals_to_create_immutables`); keep `flutter analyze` at "No issues found!".

### Backend (FastAPI)

```bash
cd backend
pip install -r requirements.txt
python run.py               # uvicorn on :8000 with reload; creates & seeds sapar.db
python -m pytest tests -v                         # all tests
python -m pytest tests/test_x.py::test_name -v    # single test
```

> `python` may be broken in some shells here; `py` (the Windows launcher) is a working fallback (`py -m pytest ...`).

Docs live at `http://localhost:8000/docs` (Swagger) and `/redoc`. API is served under `/api/v1`.

### Docker (prod-like)

```bash
cd backend
docker compose up -d --build     # --build is REQUIRED to pick up code changes (see below)
docker compose down
```

`backend/.env` must define `SECRET_KEY` (and the `XPAYMENT_*` keys). `docker-compose.yml` uses `${SECRET_KEY:?...}`, so **even `docker compose down` fails** if it is missing. Generate one with `python -c "import secrets;print(secrets.token_urlsafe(48))"`. `.env` is not committed.

## Architecture — things that span multiple files

### Backend is baked into the Docker image
Only `./data`, `./backups`, `./uploads` are volume-mounted; the application code is copied into the image at build time. Any Python change therefore needs `docker compose up -d --build`, not a plain restart.

### Schema migrations are imperative, not Alembic
There is no migration tool. On startup `main.py` calls `Base.metadata.create_all` (which only creates *missing* tables/columns on fresh SQLite) and then `seed_data`. Columns added to existing tables are applied by `ensure_marketing_schema()` in `backend/app/seed.py`, which runs `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` **and only on PostgreSQL** (it no-ops on SQLite). So when you add a column to a model, you must **also** add the matching `ALTER TABLE` there, or existing Postgres databases will be missing it. Column defaults in `_MARKETING_COLUMNS` and the inline `ALTER`s must stay in sync with the models.

### Backend module layout
Each feature under `backend/app/` is a self-contained package with `models.py` (SQLAlchemy), `schemas.py` (Pydantic v2, uses `populate_by_name` + aliases for camelCase⇄snake_case), and `router.py`. Routers are registered in `main.py` with `prefix=settings.api_v1_prefix` (`/api/v1`). Features: `auth agencies tours bookings payments notifications storage favorites reviews search promo referrals admin crm legal tickets`. Cross-cutting: `core/` (config, JWT, passwords), `database.py`, `dependencies.py` (JWT auth, `get_current_user`). Middleware stack in `main.py`: SlowAPI rate limiting, security headers, input sanitization, CORS. Auth roles: `client`, `agency`, `admin`.

### Client API layer & base-URL resolution
`lib/services/api_service.dart` is a single static service wrapping all HTTP. Base URL is resolved automatically (`defaultBaseUrl` / `detectWorkingBaseUrl`):
- **Web** → same-origin `/api/v1` (nginx proxies), or `http://<host>:8000/api/v1` when host is local.
- **Mobile debug** → probes candidate localhost addresses (`127.0.0.1`, `10.0.2.2` for the Android emulator, `localhost`, LAN IP) and picks the first that answers.
- **Release** → always `_prodBaseUrl` (`https://sapargo.kz/api/v1`), overridable with `--dart-define=API_BASE_URL=...`.

`_useLocalBackend` is true **only** for non-web debug builds. The JWT is kept in `flutter_secure_storage`, not SharedPreferences.

### Offline / mock fallback (debug only)
When the backend is unreachable in debug, `ApiService` serves built-in **mock tours** (e.g. `antalya-7n`) and demo reviews so the UI is never empty. These mock tours **do not exist in the DB**, so any write against them (e.g. posting a review) 404s server-side. For that reason review/favorite writes fall back to **in-memory stores** (`_localReviews`, `_localReviewPhotos`, `_localFavoriteIds`) that are merged into reads and live only for the app session. Locally-attached review photos are referenced as `local://<reviewId>/<index>` and resolved via `ApiService.localReviewPhoto`. Release builds never invent data.

### Localization
Tri-lingual (RU/KZ/EN) via `LocaleService.tr('key')` with per-language maps in `lib/services/locale_service.dart`. Add every new key to **all three** language maps.

### Theme
`lib/theme/` holds `AppColors` (brand teal `#0F6E56` + coral accent) and `AppText` (Google Fonts `sora`/`work`, helpers `h1..h4`, `sora()`, `work()`). Use these rather than raw `Color`/`TextStyle`. Detail popups across the app use the shared `lib/widgets/detail_sheet.dart` (`DetailSheet.show`) bottom-sheet pattern.

## Flutter hot reload caveat
Structural changes — new fields, new classes, and especially `const` mock data in models — are **not** picked up by Hot Reload (`r`). Use Hot **Restart** (`R`) after such edits, or the app keeps rendering the old shape.

## Gotcha: AlertDialog + scrollable viewports
`AlertDialog` sizes its content through `IntrinsicWidth`, and scroll viewports (`ListView`, `SingleChildScrollView`) cannot report intrinsic dimensions — the dialog then fails to lay out and only the dim barrier shows. Give dialog content a fixed width (`SizedBox(width: ...)`) and use a `Row` (not a `ListView`) for horizontal strips inside it.
