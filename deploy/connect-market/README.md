# Connect Market deployment

Connect Market is our fork of Spree. It runs at **https://market.cnt.me**:

| Path | What |
| --- | --- |
| `/dashboard` | Admin dashboard; sign-in through Connect ID (Zitadel) only |
| `/sellers` | Seller panel; email and password |
| `/api/v3/store`, `/api/v3/admin`, `/api/v3/seller` | REST APIs |
| `/api/v3/admin/mcp` | MCP server for the back office |

## Layout

- `Dockerfile` — one image built from the repository root. It holds the Rails app (`server/`, which runs the Spree gems of this monorepo) and the dashboard and seller panel, built from `packages/`.
- `compose.yml` — PostgreSQL, Rails (Solid Queue runs inside Puma) and Caddy, which handles TLS. Only Caddy publishes ports.
- `deploy.sh` — runs on the server: switches to an image and waits for `/up`.
- `env.example` — the server's `.env`. The real file lives only on the server.

## Server

- RepoCloud VPS `connect-marketplace` (instance 55060), 2 vCPU / 4 GB, Ubuntu 24.04.
- The app lives in `/opt/marketplace`, owned by the `deploy` user, which CI uses.
- DNS: bunny.net zone `cnt.me`, A record `market`.

## Releasing

Publish a GitHub Release whose tag starts with `market-v`:

```bash
gh release create market-v2026.12.06 --target main --generate-notes
```

`.github/workflows/connect-deploy.yml` builds `ghcr.io/cnt-ai-corp/connect-marketplace:<tag>`, copies `compose.yml`, `Caddyfile` and `deploy.sh` to the server, and runs the deploy. Migrations run when the container starts. To redeploy any ref, run the workflow by hand.

The workflow needs these settings:
- secret `MARKETPLACE_SSH_KEY` — the `deploy` user's private key;
- secret `MARKETPLACE_KNOWN_HOSTS` — the server's host key;
- variable `MARKETPLACE_HOST` — the server address.

## Upstream

Upstream Spree is merged into `main` with the `sync-marketplace` Claude Code skill. Every Monday, `connect-upstream-check.yml` opens an issue when `main` falls behind. It also switches off upstream workflows, because only `connect-*.yml` run in this fork.

## Connect ID

The OIDC client `cnt-market-web` lives in the `connect` project of Connect ID. Its issuer is `https://login.cnt.me`, and its redirect is `https://market.cnt.me/api/v3/admin/auth/callback/zitadel`. A Connect ID login never creates an admin. It links to an existing admin whose email matches the verified Connect ID email, so invite admins with their Connect ID email first. Password sign-in is off (`CONNECT_ID_PASSWORD_LOGIN=false`, a repository variable). Spree has no SSO for the seller panel yet, so sellers sign in with email and password.
