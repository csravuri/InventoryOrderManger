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

### 1. Database (Managed by Prisma)
Create `api/.env` from `api/.env.example` and set `DATABASE_URL` (local PostgreSQL 17 or Supabase Transaction Pooler):
```bash
cd api
cp .env.example .env
npm install
npx prisma db push      # or `npx prisma migrate dev --name init`
```
Optional Supabase extras in Supabase **SQL Editor** (RLS policies, no-delete triggers, and `item-images` Storage bucket):
- [`supabase/storage_setup.sql`](supabase/storage_setup.sql)
- [`supabase/migrations/0001_init.sql`](supabase/migrations/0001_init.sql) (optional RLS/trigger reference — Prisma manages the tables/columns)

### 2. Node.js API (Local or Oracle VPS)
```bash
cd api
npm test
npm run dev
```
Check `http://localhost:3000/health` (`{"status":"ok","db":"connected","orm":"prisma",...}`).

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
