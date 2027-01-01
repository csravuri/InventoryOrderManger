# 02 — Cloudflare R2 Setup for Item Photos (Local & Production)

Cloudflare R2 stores compressed item photos with **S3-compatible APIs** and **zero egress fees** (free tier includes generous monthly storage and read/write quotas — Cloudflare requires a payment method on file to activate R2 even if usage stays within free limits).

> **Status:** R2 presigned upload is now wired in `api/` (`POST /v1/shops/:shopId/images/upload-url`) and `mobile/lib/data/services/image_service.dart`. Until `R2_*` env vars are set in `api/.env`, the API returns `503` cleanly and the phone keeps local photo file paths so saving items never breaks.

---

## Object Key & Image Rules

Keep photos small and organized by shop so multi-shop data never collides:

- **Key pattern:** `shops/{shopId}/items/{itemId}.jpg`
- **Client compression:** Already set in `ImageService` (`maxWidth: 800`, `maxHeight: 800`, `imageQuality: 70`, JPEG ~60–150 KB each → thousands of photos fit easily in 1 GB).
- **Recommended upload flow (presigned PUT URL):**
  1. Flutter asks the Node.js API: `POST /v1/shops/:shopId/images/upload-url` (authenticated with Supabase JWT + shop membership check).
  2. Node.js API signs a short-lived (e.g. 5 min) R2 `PutObject` URL using `@aws-sdk/client-s3` + `@aws-sdk/s3-request-presigner`.
  3. Flutter uploads the JPEG bytes **directly** to R2 using `PUT` (does not consume Oracle VPS RAM/bandwidth).
  4. Flutter saves the resulting public CDN URL (e.g. `https://images.yourdomain.com/shops/{shopId}/items/{itemId}.jpg`) as the item's `imagePath` and queues `ITEM_UPSERT`.

> **Security rule:** Never embed `R2_ACCESS_KEY_ID` or `R2_SECRET_ACCESS_KEY` in the Flutter app.

---

## Part A — Create Buckets (Dev & Production)

1. Log in to **Cloudflare Dashboard → R2 Object Storage**.
2. Create **two separate buckets** (so local test uploads never pollute production):
   - Local/dev: `io-manager-items-dev`
   - Production: `io-manager-items-prod`
3. Location hint: choose **APAC** (closest to India / Singapore).

### Configure Public Read Access
Choose one option per bucket:

- **Production (recommended):** Bucket → **Settings → Custom Domains → Connect Domain**:
  - Dev: `dev-images.yourdomain.com`
  - Prod: `images.yourdomain.com`
  - Gives HTTPS, Cloudflare edge caching, and lets you swap buckets later without changing image URLs saved in Postgres.
- **Quick local/testing option (no domain yet):** Bucket → **Settings → Public Development URL (`r2.dev`) → Enable** (rate-limited; avoid for heavy production traffic).

### Configure CORS Policy
Bucket → **Settings → CORS Policy → Add** (needed if you ever add a web app or browser preview):

```json
[
  {
    "AllowedOrigins": ["*"],
    "AllowedMethods": ["GET", "PUT", "HEAD"],
    "AllowedHeaders": ["Content-Type"],
    "ExposeHeaders": ["ETag"],
    "MaxAgeSeconds": 3600
  }
]
```

*(Tighten `AllowedOrigins` to your production web domain when you build a web client.)*

### Optional Cache Headers / Lifecycle
- When signing `PutObject`, set `ContentType: "image/jpeg"` and `CacheControl: "public, max-age=86400"` (use a timestamped filename like `{itemId}-{ts}.jpg` if you want long immutable caching when replacing photos).

---

## Part B — Create Scoped API Tokens

1. Cloudflare Dashboard → **R2 → Manage R2 API Tokens → Create API token**.
2. Create separate tokens for **dev** and **prod**:
   - **Permissions:** `Object Read & Write`
   - **Specify bucket(s):** Select **only** `io-manager-items-dev` (for dev token) or `io-manager-items-prod` (for prod token).
   - Never use an account-wide admin token.
3. Copy these values immediately (secret is shown once):
   - **Account ID** (from R2 Overview page URL / right sidebar)
   - **Access Key ID**
   - **Secret Access Key**
   - S3 endpoint format: `https://<R2_ACCOUNT_ID>.r2.cloudflarestorage.com`

---

## Part C — Environment Variables

### Local (`api/.env`)
```env
R2_ACCOUNT_ID=YOUR_ACCOUNT_ID
R2_ACCESS_KEY_ID=YOUR_DEV_ACCESS_KEY_ID
R2_SECRET_ACCESS_KEY=YOUR_DEV_SECRET_ACCESS_KEY
R2_BUCKET_NAME=io-manager-items-dev
R2_PUBLIC_BASE_URL=https://pub-YOUR_DEV_ID.r2.dev
```

*(Alternative for completely offline local testing without R2: keep photos as local file paths on the Android device — `ImageService` already falls back to local file paths when offline or unconfigured.)*

### Production (Oracle VPS `api/.env`)
```env
R2_ACCOUNT_ID=YOUR_ACCOUNT_ID
R2_ACCESS_KEY_ID=YOUR_PROD_ACCESS_KEY_ID
R2_SECRET_ACCESS_KEY=YOUR_PROD_SECRET_ACCESS_KEY
R2_BUCKET_NAME=io-manager-items-prod
R2_PUBLIC_BASE_URL=https://images.yourdomain.com
```

---

## Part D — Quick Verification (Test Upload & Read)

Using AWS CLI (installed optionally) or Node:

```powershell
# Quick check once AWS CLI is installed (replace placeholders)
aws s3 cp test.jpg s3://io-manager-items-dev/shops/test/test.jpg `
  --endpoint-url https://YOUR_ACCOUNT_ID.r2.cloudflarestorage.com
```

Then open `<R2_PUBLIC_BASE_URL>/shops/test/test.jpg` in a browser — you should see the image load over HTTPS. Delete the test object afterward from the Cloudflare dashboard.

---

## Code Wiring Needed to Switch from Supabase Storage to R2

When you're ready to enable R2 in code, these are the exact 3 small edits:

1. **`api/`**: install `@aws-sdk/client-s3` and `@aws-sdk/s3-request-presigner`, validate the 5 `R2_*` vars in `api/src/config.ts`, and add `POST /v1/shops/:shopId/images/upload-url` (protected by `requireAuth` + `requireShopMember`) returning `{ uploadUrl, publicUrl, objectKey }`.
2. **`mobile/`**: update `mobile/lib/data/services/image_service.dart` to call that API endpoint and HTTP `PUT` the compressed JPEG bytes to `uploadUrl` (keeping the existing offline local-file fallback when offline).
3. **Cleanup**: remove `supabase/storage_setup.sql` usage once all photos live on R2.
