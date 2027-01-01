# 02 — Supabase Storage Setup for Item Photos (Local & Production)

Item photos are stored in **Supabase Storage** (bucket **`item-images`**) — no extra cloud account or API server storage credentials needed.

> **Free-tier capacity:** Supabase includes **1 GB** of file storage free. `ImageService` compresses every photo to max `800×800` JPEG at quality `70` (~60–150 KB each), which fits thousands of item photos easily.

---

## How Uploads Work

1. Worker picks or captures a photo on Android (`mobile/lib/data/services/image_service.dart`).
2. Flutter uploads it directly to Supabase Storage using the signed-in user's session:
   - Bucket: `item-images`
   - Object path: **`{shopId}/{itemId}.jpg`**
3. Supabase returns the public HTTPS URL, which is saved in the item's `imagePath` and synced via `ITEM_UPSERT`.
4. If the phone is **offline**, in **Demo Mode**, or Supabase isn't configured yet, `ImageService` falls back to saving the local file path so item creation never fails.

---

## Part A — Local Testing

- **Offline Demo Mode (no Supabase needed):** Photos stay on the device as local files automatically.
- **Connected Local Dev (against dev Supabase project):** Run the SQL setup in Part B on your dev Supabase project, then pass `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_PUBLISHABLE_KEY=...` to `flutter run`.
- **No extra env vars in `api/.env`:** The Node.js API doesn't handle image bytes or need storage keys at all.

---

## Part B — Production Setup (Supabase Dashboard)

### Prerequisite
Make sure `public.is_shop_member(uuid)` exists in your Supabase database (it's defined in [`supabase/migrations/0001_init.sql`](../supabase/migrations/0001_init.sql)) **and** that the `shop_members` table has been pushed by Prisma.

### Run Storage Bucket & Policies SQL
1. Open Supabase Dashboard → **SQL Editor**.
2. Run [`supabase/storage_setup.sql`](../supabase/storage_setup.sql).

This creates:
- Public read bucket **`item-images`**
- `INSERT` and `UPDATE` policies allowing authenticated users to upload **only** inside `{shop_id}/...` for shops where `public.is_shop_member(shop_id)` is true (with a UUID folder regex guard so invalid folder names fail cleanly).

### Verify in Supabase
1. In the app (signed in to a real shop), edit an item → attach a photo → save.
2. Open Supabase Dashboard → **Storage → `item-images` → `{shopId}`**.
3. Confirm `{itemId}.jpg` exists and its public URL opens in a browser.
