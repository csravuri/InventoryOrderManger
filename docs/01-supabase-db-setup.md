# 01 — Supabase Database & Auth Setup (Local & Production)

Database schema and migrations are managed by **Prisma 6** ([`api/prisma/schema.prisma`](../api/prisma/schema.prisma)). Supabase is used for:

- **Production PostgreSQL database**
- **Authentication** (email/password sign-in, JWT verification, worker lookup)

> **Free-tier caveat:** Supabase free projects pause after **7 days of zero activity**. An active shop won't hit this, and you can resume a paused project with one click in the Supabase dashboard.

---

## Part A — Local Setup (PostgreSQL 17 + Dev Supabase Auth)

### 1. Create the Local Database
This PC already runs `postgresql-x64-17` on `localhost:5432`. In PowerShell:

```powershell
$env:PGPASSWORD = "YOUR_LOCAL_POSTGRES_PASSWORD"
& "C:\Program Files\PostgreSQL\17\bin\psql.exe" -U postgres -h localhost -c "CREATE DATABASE iomanager;"
```

*(If `iomanager` already exists, skip this command.)*

### 2. Configure `api/.env`
```powershell
cd d:\Applications\InventoryOrderManger\api
Copy-Item .env.example .env
notepad .env
```

Set:
```env
PORT=3000
DATABASE_URL="postgresql://postgres:YOUR_LOCAL_POSTGRES_PASSWORD@localhost:5432/iomanager?schema=public"
SUPABASE_URL=https://YOUR_DEV_PROJECT_REF.supabase.co
SUPABASE_SECRET_KEY=sb_secret_YOUR_DEV_KEY
ALLOWED_ORIGINS=*
```

> **Tip:** You can use one small Supabase project for local Auth testing initially, or create separate `io-manager-dev` and `io-manager-prod` projects (recommended before launching to real shops).

### 3. Push Schema & Verify with Prisma
```powershell
cd d:\Applications\InventoryOrderManger\api
npm install
npm run prisma:push        # syncs schema.prisma directly to local DB
npm run prisma:generate    # generates Prisma Client
npm run dev
```

Verify:
- Open `http://localhost:3000/health` → expect `{"status":"ok","db":"connected","orm":"prisma",...}`
- Optional visual DB browser: `npm run prisma:studio`

> **Why no SQL shim is needed:** `api/prisma/schema.prisma` stores user IDs as plain UUID columns (no cross-schema foreign key to `auth.users`), so Prisma works identically on plain local PostgreSQL 17 and Supabase PostgreSQL.

### 4. Creating Versioned Migrations (When Schema Changes)
Once you're ready to track schema history under `api/prisma/migrations/`:

```powershell
cd d:\Applications\InventoryOrderManger\api
npx prisma migrate dev --name init
```

Commit the generated `api/prisma/migrations/` folder to Git so production applies the exact same SQL.

---

## Part B — Production Setup (Supabase Cloud)

### 1. Create the Supabase Project
1. Go to Supabase Dashboard → **New project**.
2. Choose **the region closest to your Oracle VPS** (for India: **Mumbai `ap-south-1`** or **Singapore `ap-southeast-1`**) — keeping API and DB in the same region gives ~5–20 ms latency instead of 150–300 ms.
3. Save the generated **Database Password** in a password manager (never commit it).

### 2. Grab Both Connection Strings
In Supabase Dashboard → **Connect** (top bar):

- **Transaction Pooler URL** (port **`6543`**) — used by the running API (`DATABASE_URL`). **Add `?pgbouncer=true`** so Prisma disables prepared statements in transaction pooling mode:
  ```env
  DATABASE_URL="postgresql://postgres.YOUR_REF:URL_ENCODED_DB_PASS@aws-0-ap-south-1.pooler.supabase.com:6543/postgres?pgbouncer=true"
  ```
- **Session Pooler / Direct URL** (port **`5432`**) — used **only** when running `prisma migrate deploy` / `prisma db push` (DDL migrations should not run through transaction pooling):
  ```env
  DIRECT_URL="postgresql://postgres.YOUR_REF:URL_ENCODED_DB_PASS@aws-0-ap-south-1.pooler.supabase.com:5432/postgres"
  ```

> **Note:** Special characters in your DB password (`@`, `#`, `:`, `/`, `?`) must be URL-encoded (e.g., `@` → `%40`). Also, Supabase Direct connections (`db.<ref>.supabase.co`) are IPv6-only unless IPv4 add-on is enabled, so prefer the **Session Pooler** (`pooler.supabase.com:5432`) from IPv4 Oracle VPS instances.

### 3. Apply the Prisma Schema to Production
From your PC or Oracle VPS (never commit the URLs):

```powershell
cd d:\Applications\InventoryOrderManger\api
$env:DATABASE_URL = "postgresql://postgres.YOUR_REF:URL_ENCODED_DB_PASS@aws-0-ap-south-1.pooler.supabase.com:5432/postgres"
npx prisma migrate deploy    # if prisma/migrations/ exists
# OR for initial push before creating migration files:
# npx prisma db push
```

*(Note: Once we add `directUrl = env("DIRECT_URL")` to `schema.prisma`, Prisma can automatically read both variables; until then, temporarily passing the port `5432` URL as `DATABASE_URL` during migrations works reliably.)*

### 4. Configure Supabase Auth (Mobile Number + OTP, India `+91`)
In Supabase Dashboard → **Authentication**:

1. **Providers → Phone**: Enable Phone sign-in.
   - **Free local/pilot testing (no SMS cost):** Scroll to **Test Phone Numbers and OTPs** and add test entries like `919876543210=123456`.
   - **Production SMS:** Connect an SMS provider supported by Supabase (e.g., Twilio, MessageBird, Vonage, or Textlocal / custom Send SMS Auth Hook for Indian DLT SMS).
2. **Providers → Email**: Can be turned **off** if you only want mobile OTP login.
3. **Project Settings → API Keys**: Copy:
   - `Project URL` → `SUPABASE_URL`
   - `Publishable` key (`sb_publishable_...`) → `SUPABASE_PUBLISHABLE_KEY` (Flutter `--dart-define`)
   - `Secret` key (`sb_secret_...`) → `SUPABASE_SECRET_KEY` (Oracle VPS `api/.env` **only**)

### 5. Optional Security Hardening in Supabase SQL Editor
Prisma's schema DSL does not express PostgreSQL **Row Level Security (RLS)** or **triggers**. After pushing tables with Prisma, run the RLS and `prevent_delete_posted()` trigger sections from [`supabase/migrations/0001_init.sql`](../supabase/migrations/0001_init.sql) in the Supabase SQL Editor (skip `create table` statements if Prisma already created them).

Why this matters:
- Blocks anyone with the public `SUPABASE_PUBLISHABLE_KEY` from reading/modifying tables via Supabase's PostgREST API directly.
- Blocks accidental physical `DELETE` of posted sales, purchases, payments, stock movements, and ledger rows even from SQL tools.

*(Then run [`supabase/storage_setup.sql`](../supabase/storage_setup.sql) for the `item-images` bucket — see [02 — Supabase Storage Item Photos](02-supabase-storage-photos.md).)*

### 6. Backups & Monitoring
- Enable Supabase **Database → Backups** (note daily automated backups are on paid plans; on the free tier, schedule a weekly `pg_dump` cron job on your Oracle VPS):
  ```bash
  pg_dump "$SESSION_POOLER_URL" --format=custom --file="/backups/iomanager_$(date +%F).dump"
  ```
- Keep at least 14 days of dumps off-box.
