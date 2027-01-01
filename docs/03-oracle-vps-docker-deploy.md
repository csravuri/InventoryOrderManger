# 03 — Oracle VPS Build & Deploy with Docker (Local & Production)

This guide covers building and testing `api/` in Docker **locally**, then deploying it to an **Oracle Cloud VPS (Ubuntu)** behind **Caddy** for automatic HTTPS (Let's Encrypt).

> **Status:** `api/Dockerfile`, `api/.dockerignore`, `docker-compose.yml`, `Caddyfile`, and root `.env.example` are committed in the repo. No paid domain is required — set `API_DOMAIN` in root `.env` to a free DuckDNS subdomain (e.g. `myshop-api.duckdns.org`) or `<VPS_IP>.sslip.io` for automatic Let's Encrypt HTTPS via Caddy.

---

## Architecture on Oracle VPS

```text
Android Phone ──HTTPS :443──► Caddy (auto TLS) ──HTTP :3000──► io-manager-api (Docker)
                                                                      │
                                                    ┌─────────────────┴─────────────────┐
                                                    ▼                                   ▼
                                        Supabase Postgres (:6543)             Supabase Auth (HTTPS)
                                        (DATABASE_URL?pgbouncer=true)
```

Oracle Always Free ARM (`VM.Standard.A1.Flex`, Ampere `arm64`) and AMD (`VM.Standard.E2.1.Micro`, `amd64`) are both supported by `node:22-slim`. Build the Docker image **directly on the VPS** (or use `docker buildx`) so CPU architecture always matches.

---

## Required Files (Templates)

### `api/Dockerfile`
```dockerfile
FROM node:22-slim AS builder
WORKDIR /app

# Prisma needs openssl on Debian slim images
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
COPY prisma ./prisma
RUN npm ci

COPY tsconfig.json ./
COPY src ./src
RUN npm run build

FROM node:22-slim AS runner
WORKDIR /app
ENV NODE_ENV=production

RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
COPY prisma ./prisma
RUN npm ci --omit=dev && npx prisma generate

COPY --from=builder /app/dist ./dist

USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["npm", "start"]
```

### `api/.dockerignore`
```text
node_modules
dist
.env
.env.*
test
*.log
```

### `docker-compose.yml` (at repo root)
```yaml
services:
  api:
    build:
      context: ./api
      dockerfile: Dockerfile
    container_name: io-manager-api
    restart: unless-stopped
    env_file:
      - ./api/.env
    expose:
      - "3000"
    # Uncomment ONLY if you want to hit port 3000 directly without Caddy (local testing):
    # ports:
    #   - "3000:3000"

  caddy:
    image: caddy:2-alpine
    container_name: io-manager-caddy
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy_data:/data
      - caddy_config:/config
    depends_on:
      - api

volumes:
  caddy_data:
  caddy_config:
```

### `Caddyfile` (at repo root)
Root `.env` sets `API_DOMAIN=iomanager.ineedpg.in` with a DNS `A` record pointing to the Oracle VPS public IP (no edits needed in `Caddyfile` — it reads `{$API_DOMAIN}`):

```caddyfile
{$API_DOMAIN} {
    reverse_proxy api:3000
}
```

---

## Part A — Local Docker Test (Your PC)

Prerequisite: **Docker Desktop** installed on Windows (not currently installed on this PC — for fast local dev without Docker, just run `npm run dev` inside `api/`).

```powershell
cd d:\Applications\InventoryOrderManger\api

# Build the image
docker build -t io-manager-api:local .

# Run against local PostgreSQL 17 on your Windows host
# Note: inside Docker, localhost points to the container, so use host.docker.internal
docker run --rm -p 3000:3000 `
  --env-file .env `
  -e DATABASE_URL="postgresql://postgres:YOUR_LOCAL_PASSWORD@host.docker.internal:5432/iomanager?schema=public" `
  io-manager-api:local
```

Verify from another terminal:
```powershell
curl http://localhost:3000/health
```
Expected: `{"status":"ok","db":"connected","orm":"prisma","service":"io-manager-api","version":"2.0.0"}`

---

## Part B — Production Setup on Oracle Cloud VPS

### 1. DNS Record
In your domain registrar / Cloudflare DNS, create an `A` record:
- **Name:** `iomanager` (under `ineedpg.in` → gives `iomanager.ineedpg.in`)
- **Value:** Your Oracle VPS **Public IPv4**
- If using Cloudflare DNS, start with **DNS only (grey cloud)** while Caddy issues its first Let's Encrypt certificate (you can switch to proxied later with SSL mode **Full (strict)**).

### 2. Open Ports 80 & 443 in **Both** Places (Classic Oracle Gotcha!)
Oracle Cloud blocks HTTP/HTTPS in **two** layers — you must allow TCP `80` and `443` in both:

1. **Oracle Cloud Console:** Networking → Virtual Cloud Networks → your VCN → Subnet → **Security List → Ingress Rules**:
   - Source `0.0.0.0/0`, TCP destination port `80`
   - Source `0.0.0.0/0`, TCP destination port `443`
   - *(Keep port `3000` **closed** to the public — Caddy proxies to it internally.)*
2. **Inside the Ubuntu VPS** (`iptables` rules ship locked down on Oracle Ubuntu images):
   ```bash
   sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 80 -j ACCEPT
   sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 443 -j ACCEPT
   sudo netfilter-persistent save
   ```
   *(If you use `ufw`, allow `OpenSSH`, `80/tcp`, and `443/tcp` too.)*

### 3. Install Docker & Docker Compose on Ubuntu VPS
```bash
ssh ubuntu@<ORACLE_VPS_PUBLIC_IP>

sudo apt-get update
sudo apt-get install -y ca-certificates curl git
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER
# Log out and back in so docker works without sudo
exit
```

Verify after reconnecting:
```bash
docker --version
docker compose version
```

### 4. Clone Repo & Create Production `api/.env`
```bash
git clone -b v2 https://github.com/csravuri/InventoryOrderManger.git /opt/io-manager
cd /opt/io-manager
nano api/.env
```

Paste your **production** values (never commit `api/.env`):
```env
PORT=3000
NODE_ENV=production
DATABASE_URL="postgresql://postgres.YOUR_REF:URL_ENCODED_DB_PASS@aws-0-ap-south-1.pooler.supabase.com:6543/postgres?pgbouncer=true"
SUPABASE_URL=https://YOUR_PROD_REF.supabase.co
SUPABASE_SERVICE_ROLE_KEY=YOUR_PROD_SERVICE_ROLE_KEY
ALLOWED_ORIGINS=*
```

Lock down file permissions:
```bash
chmod 600 api/.env
```

### 5. Apply Database Schema (One Time / Before Each Schema Change)
Run migrations using the **Session Pooler (`:5432`)** URL — **not** port `6543`:

```bash
cd /opt/io-manager/api
docker run --rm -v "$(pwd):/app" -w /app \
  -e DATABASE_URL="postgresql://postgres.YOUR_REF:URL_ENCODED_DB_PASS@aws-0-ap-south-1.pooler.supabase.com:5432/postgres" \
  node:22-slim sh -c "apt-get update -qq && apt-get install -y -qq openssl >/dev/null && npm ci && npx prisma migrate deploy"
```

*(If `api/prisma/migrations/` hasn't been generated yet, replace `migrate deploy` with `db push`.)*

### 6. Build & Start Production Containers
```bash
cd /opt/io-manager
docker compose up -d --build
docker compose ps
docker compose logs -f --tail=50
```

### 7. Verify HTTPS Endpoint
```bash
curl https://iomanager.ineedpg.in/health
```
Expected: `{"status":"ok","db":"connected","orm":"prisma","service":"io-manager-api","version":"2.0.0"}`

---

## Day-to-Day Updates & Rollbacks

### Deploy a New Commit
```bash
cd /opt/io-manager
git pull origin v2
# If schema changed, apply migrations using the port 5432 Session Pooler URL first!
docker compose up -d --build api
docker image prune -f
```

### Quick Rollback
```bash
cd /opt/io-manager
git log -n 10 --oneline
git checkout <GOOD_COMMIT_SHA>
docker compose up -d --build api
```

*(Because we commit every major change cleanly on `v2`, rolling back the API container takes under a minute.)*

### Useful Ops Commands
```bash
docker compose logs -f api       # tail API logs
docker compose logs -f caddy     # check TLS cert renewal / proxy errors
docker compose restart api       # restart API without rebuilding
docker compose down              # stop stack (data stays safe in Supabase)
```
