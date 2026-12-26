# Songbook API Server

Backend API (FastAPI + Django + SQLite) for Songbook v2: catalog sync, SongCast real-time rooms, CrossTrack editor sync, song proposals, feedback threads, admin API, optional stateless Google Drive OAuth proxy, and static hosting for the Web PWA and landing page.

- [API v2 contract](docs/API_V2.md)
- Interactive OpenAPI docs: `/docs` (schema at `/openapi.json`)
- Health check: `GET /health`
- Prometheus metrics: `GET /metrics`

## Self-Hosting with Docker Compose

1. Set a strong `DJANGO_SECRET_KEY` (required when `DEBUG=false`) in your environment or a `.env` file next to `docker-compose.yaml`:

```bash
cat > .env <<EOF
DJANGO_SECRET_KEY=$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')
ALLOWED_HOSTS=songbook.example.com,localhost,127.0.0.1
DJANGO_CSRF_TRUSTED_ORIGIN=https://songbook.example.com
EOF
```

2. Build and start the server:

```bash
docker compose up -d --build
```

The container automatically runs Django migrations (`crude/djangoapp/migrate.sh`) on startup against `/src/db/crude.sqlite` stored in the `songbook_db` named volume (so fresh installs start with an empty database).

3. Verify it is running:

```bash
curl http://127.0.0.1:8000/health
```

### Mounting the Flutter Web PWA (Optional)

Build the Web app from `flutter/` in the `songbook` repository and mount the resulting bundle read-only at `/src/static/app` (uncomment the volume line in `docker-compose.yaml`):

```yaml
volumes:
  - songbook_db:/src/db
  - ./static/app:/src/static/app:ro
```

## Admin Setup

Create a Django superuser for `/admin/`:

```bash
docker compose exec songbook-api-v2 python crude/djangoapp/manage.py createsuperuser
```

Create a scoped, database-backed token for `/api/v2/admin/...` (printed once; stored only as a SHA-256 hash):

```bash
docker compose exec songbook-api-v2 python crude/djangoapp/manage.py create_admin_token \
  --name "my-admin" \
  --scopes "songs:write,artists:write,proposals:review,feedback:reply" \
  --expires-in 365d
```

Pass `--expires-in none` for a non-expiring token. Revoke or inspect tokens in `/admin/`.

## Environment Variables

| Variable | Default | Purpose |
|---|---|---|
| `DJANGO_SECRET_KEY` | *(required when `DEBUG=false`)* | Django signing key. Must be a strong non-default value in production. |
| `DEBUG` | `false` | Enables Django debug mode when set to `true`. |
| `ALLOWED_HOSTS` | `localhost,127.0.0.1` *(Compose)* / `songbook.igrek.dev,localhost,127.0.0.1,testserver` *(app)* | Comma-separated allowed hostnames. |
| `DJANGO_CSRF_TRUSTED_ORIGIN` | *(defaults to `*.igrek.dev`)* | Single trusted origin for Django admin CSRF checks (set to your `https://` URL). |
| `TRUSTED_PROXY_IPS` | `127.0.0.0/8,::1/128,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16` | Comma-separated proxy CIDRs trusted for `X-Forwarded-For` client IP resolution. |
| `TZ` / `TIME_ZONE` | `Europe/Warsaw` | Timezone for scheduled tasks and timestamps. |
| `GOOGLE_DRIVE_CLIENT_ID` | *(unset)* | Optional OAuth client ID for stateless Google Drive sync token exchange. |
| `GOOGLE_DRIVE_CLIENT_SECRET` | *(unset)* | Optional OAuth client secret paired with `GOOGLE_DRIVE_CLIENT_ID`. |
| `GOOGLE_DRIVE_REDIRECT_ALLOWLIST` | *(unset)* | Optional comma-separated extra allowed OAuth redirect URIs (loopback `localhost`/`127.0.0.1` is allowed automatically). |
| `SLACK_DIGEST_WEBHOOK_URL` | *(unset)* | Optional Slack Incoming Webhook URL for daily feedback/proposal digests. |
| `SLACK_DIGEST_TIME` | `20:00` | Daily digest time (`HH:MM` in `TZ`). |
| `SONGBOOK_ADMIN_BASE_URL` | `https://songbook.igrek.dev/admin/` | Admin URL included in Slack digest messages. |
| `ANDROID_APP_LINK_SHA256_CERT_FINGERPRINTS` | *(unset)* | Optional comma-separated extra SHA-256 cert fingerprints served in `assetlinks.json`. |
| `SONGBOOK_WEB_APP_DIR` | `static/app` | Directory served at `/app/`. |
| `SONGBOOK_LANDING_DIR` | `static/landing` | Directory served at `/`. |
| `RELEASE_VERSION` / `GIT_VERSION` | `dev` | Optional build/version metadata reported by `GET /health`. |

## Reverse Proxy & Storage Notes

- Serve behind HTTPS (for example nginx or Caddy) and forward `X-Forwarded-For` and WebSocket upgrade headers for `/api/v2/cast/{short_id}/events/ws`.
- Back up the SQLite database safely while running with `sqlite3 crude.sqlite ".backup /path/to/backup.sqlite"`.
- Rate limiting is in-process, matching a single-worker deployment.

## Local Development

```bash
make venv
. venv/bin/activate
make db-recreate
make run
```

Run tests with:

```bash
make test
```

## Endpoints Overview

- `GET /` - static landing page
- `GET /app/` - Flutter Web PWA (if mounted/present)
- `GET /song?d=DATA` - legacy shared song link
- `GET /health`, `GET /metrics`, `GET /docs` - operations and OpenAPI schema
- `/api/v2/...` - canonical API documented in [docs/API_V2.md](docs/API_V2.md)
- `/api/editor/...`, `/api/cast/...` - legacy unversioned aliases kept for older clients
