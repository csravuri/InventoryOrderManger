# IO Manager v2 — Setup & Deployment Guides

These guides cover **Local development** and **Production** setup for the full stack:

- **Android App**: Flutter (`mobile/`, package `com.csravuri.iomanager`, offline-first SQLite)
- **Backend API**: Node.js 22 + TypeScript + Express + Prisma 6 (`api/`, Docker on Oracle VPS)
- **Database & Auth**: PostgreSQL managed by **Prisma** (Local PostgreSQL 17 for dev; **Supabase** PostgreSQL + Supabase Auth for production)
- **Item Photos**: **Cloudflare R2** (S3-compatible object storage, zero egress fees)

```mermaid
flowchart LR
  Phone["Android App (Flutter + SQLite)"]
  Caddy["Oracle VPS (Caddy HTTPS)"]
  API["Docker Container (Node.js + Prisma API)"]
  SupaAuth["Supabase Auth"]
  SupaDB["Supabase PostgreSQL (Transaction Pooler)"]
  R2["Cloudflare R2 (Item Photos)"]

  Phone -->|"Supabase JWT + Sync / Reports"| Caddy
  Caddy --> API
  API -->|"DATABASE_URL"| SupaDB
  API -->|"Verify JWT / List Users"| SupaAuth
  Phone -->|"Sign in / Refresh session"| SupaAuth
  Phone -->|"Presigned PUT (via API)"| R2
  Phone -->|"Public CDN GET"| R2
```

## Guides

1. [01 — Supabase Database & Auth Setup](01-supabase-db-setup.md) (Local PostgreSQL 17 + Production Supabase + Prisma)
2. [02 — Cloudflare R2 Item Photos Setup](02-cloudflare-r2-photos.md) (Bucket, tokens, CORS, local & production flow)
3. [03 — Oracle VPS Build & Deploy with Docker](03-oracle-vps-docker-deploy.md) (Local Docker + Oracle Cloud Ubuntu + Caddy HTTPS)
4. [04 — Android Build, Run & Play Store Release](04-android-build-and-run.md) (Emulator, phone, keystore, AAB release)

## Environment Variables Cheat Sheet

### Backend API (`api/.env` — never commit!)

| Variable | Local | Production (Oracle VPS) |
|---|---|---|
| `PORT` | `3000` | `3000` (behind Caddy) |
| `NODE_ENV` | `development` | `production` |
| `DATABASE_URL` | `postgresql://postgres:PASS@localhost:5432/iomanager?schema=public` | Supabase Transaction Pooler (`:6543/postgres?pgbouncer=true`) |
| `DIRECT_URL` *(for migrations only)* | Same as `DATABASE_URL` | Supabase Direct / Session Pooler (`:5432/postgres`) |
| `SUPABASE_URL` | Your dev Supabase project URL | Your prod Supabase project URL |
| `SUPABASE_SERVICE_ROLE_KEY` | Dev service-role key (server only!) | Prod service-role key (server only!) |
| `ALLOWED_ORIGINS` | `*` | `*` (mobile app doesn't send browser CORS origins; restrict if adding web later) |
| `R2_ACCOUNT_ID` *(once wired)* | Dev R2 account ID | Prod R2 account ID |
| `R2_ACCESS_KEY_ID` *(once wired)* | Dev scoped R2 key | Prod scoped R2 key |
| `R2_SECRET_ACCESS_KEY` *(once wired)* | Dev scoped R2 secret | Prod scoped R2 secret |
| `R2_BUCKET_NAME` *(once wired)* | `io-manager-items-dev` | `io-manager-items-prod` |
| `R2_PUBLIC_BASE_URL` *(once wired)* | `https://dev-images.yourdomain.com` | `https://images.yourdomain.com` |

### Flutter Android App (`--dart-define` — public values only!)

| Variable | Local (Emulator) | Local (Physical Phone) | Production |
|---|---|---|---|
| `SUPABASE_URL` | `https://DEV_REF.supabase.co` | `https://DEV_REF.supabase.co` | `https://PROD_REF.supabase.co` |
| `SUPABASE_ANON_KEY` | Dev anon/publishable key | Dev anon/publishable key | Prod anon/publishable key |
| `API_BASE_URL` | `http://10.0.2.2:3000` | `http://<PC_LAN_IP>:3000` | `https://api.yourdomain.com` |

> **Security rule:** Never pass `SUPABASE_SERVICE_ROLE_KEY`, `DATABASE_URL`, or `R2_SECRET_ACCESS_KEY` into the Flutter app or commit `.env` / keystore files to Git.

## Current Repo Status (Docs vs Code)

- **Already implemented:**
  - Prisma 6 schema (`api/prisma/schema.prisma`) and Node.js API (`api/`)
  - Docker deployment files (`api/Dockerfile`, `api/.dockerignore`, `docker-compose.yml`, `Caddyfile`, root `.env.example`)
  - Cloudflare R2 presigned-upload endpoint (`POST /v1/shops/:shopId/images/upload-url`) and Flutter R2 upload client (`mobile/lib/data/services/image_service.dart`, with offline local-file fallback)
  - Flutter Android app (`mobile/`), debug-only `usesCleartextTraffic="true"`, version `2.0.0+6` (above legacy `1.5` build `5`), and optional `android/key.properties` release signing loader
- **What you still supply (secrets / infra only):**
  - `api/.env` (`DATABASE_URL`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, optional `R2_*`)
  - Root `.env` (`API_DOMAIN`, e.g. free `myshop-api.duckdns.org` or `<VPS_IP>.sslip.io` — no paid domain required!)
  - `mobile/android/key.properties` + `.jks` upload keystore (only needed for Play Store AAB release)
