# IO Manager (v2)

Offline-first, multi-shop inventory & counter sales app for Android, backed by Node.js API (Render) + Supabase (PostgreSQL, Auth, Storage).

## Repository Layout

- `mobile/` — Flutter Android app (`com.csravuri.iomanager`), SQLite offline storage, multi-shop hamburger drawer, cheapest-combination price-pack calculator, WhatsApp text bill share.
- `api/` — Node.js 22 + TypeScript Express API (deployable to Render free tier via `render.yaml`).
- `supabase/` — PostgreSQL schema migrations, RLS policies, immutability triggers, atomic RPC helpers, and Storage setup.
- `shared/` — Shared pricing test vectors (`pricing_test_vectors.json`) executed by both `api/` and `mobile/` tests.
- `legacy/` — Archived .NET MAUI v1 app.
- `docs/` — Product requirements document (PRD).

## Quick Start

### 1. Supabase
1. Open your Supabase project -> **SQL Editor**.
2. Run [`supabase/migrations/0001_init.sql`](supabase/migrations/0001_init.sql).
3. Run [`supabase/storage_setup.sql`](supabase/storage_setup.sql).

### 2. Node.js API (Local or Render)
```bash
cd api
cp .env.example .env   # Fill SUPABASE_URL & SUPABASE_SERVICE_ROLE_KEY
npm install
npm test
npm run dev
```
For Render: deploy using [`render.yaml`](render.yaml) (free plan) and set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in Render Environment Variables.

### 3. Flutter Android App
Run immediately in **Offline Demo Mode** (2 pre-loaded independent shops) without any backend keys:
```bash
cd mobile
flutter pub get
flutter test
flutter run
```
To connect your Supabase project + Render API:
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY \
  --dart-define=API_BASE_URL=https://YOUR_RENDER_SERVICE.onrender.com
```
Never pass `SUPABASE_SERVICE_ROLE_KEY` to the Flutter app.
