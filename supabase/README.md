# Supabase Setup

1. Open your Supabase project dashboard -> **SQL Editor**.
2. Run [`migrations/0001_init.sql`](migrations/0001_init.sql).
3. Run [`storage_setup.sql`](storage_setup.sql) to create the `item-images` bucket for compressed item photos.
4. Collect your settings:
   - `DATABASE_URL` (Supabase **Connect -> Transaction pooler**, port `6543`) -> used by `api/` for atomic Postgres transactions.
   - `SUPABASE_URL` -> used by both `api/` and `mobile/`.
   - `SUPABASE_PUBLISHABLE_KEY` (`sb_publishable_...`) -> used by `mobile/` only.
   - `SUPABASE_SECRET_KEY` (`sb_secret_...`) -> used by `api/` **ONLY**. Never put this key in the Flutter app or commit it to Git.

## Local Plain PostgreSQL 17 (optional dev testing)

> Do **not** run `local_postgres_shim.sql` on Supabase.

1. Create a database named `iomanager`.
2. Run [`local_postgres_shim.sql`](local_postgres_shim.sql), then [`migrations/0001_init.sql`](migrations/0001_init.sql).
3. Set `DATABASE_URL="postgresql://postgres:YOUR_PASSWORD@localhost:5432/iomanager?schema=public"` in `api/.env`.
