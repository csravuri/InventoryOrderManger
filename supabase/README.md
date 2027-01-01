# Supabase Setup

1. Open your Supabase project dashboard -> **SQL Editor**.
2. Run [`migrations/0001_init.sql`](migrations/0001_init.sql).
3. Run [`storage_setup.sql`](storage_setup.sql) to create the `item-images` bucket for compressed item photos.
4. Collect your keys from **Project Settings -> API**:
   - `SUPABASE_URL` -> used by both `api/` and `mobile/`
   - `SUPABASE_ANON_KEY` (publishable key) -> used by `mobile/` only
   - `SUPABASE_SERVICE_ROLE_KEY` -> used by `api/` (Render env var) **ONLY**. Never put this key in the Flutter app or commit it to Git.
