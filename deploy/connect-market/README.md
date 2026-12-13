# Connect Market deployment

Документация для разработчиков и подключения AI-агентов: `docs/README.ru.md`.

Connect Market is our fork of Spree. It runs at **https://market.cnt.me**:

| Path | What |
| --- | --- |
| `/` | Storefront for customers ([connect-market-storefront](https://github.com/cnt-ai-corp/connect-market-storefront), Next.js) |
| `/dashboard` | Admin dashboard |
| `/sellers` | Seller panel |
| `/api/v3/store`, `/api/v3/admin`, `/api/v3/seller` | REST APIs |
| `/api/v3/admin/mcp` | MCP server for the back office |

## Layout

- `Dockerfile` — one image built from the repository root. It holds the Rails app (`server/`, which runs the Spree gems of this monorepo) and the dashboard and seller panel, built from `packages/`.
- `compose.yml` — PostgreSQL, Rails (Solid Queue runs inside Puma), the storefront and Caddy, which handles TLS. Only Caddy publishes ports.
- `Caddyfile` — sends the API, dashboards, uploads and Rails tooling to Rails, and every other path to the storefront.
- `deploy.sh` — runs on the server: switches to a Rails image and a storefront image and waits until both are healthy.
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

`.github/workflows/connect-deploy.yml` builds `ghcr.io/cnt-ai-corp/connect-marketplace:<tag>` and the storefront image `ghcr.io/cnt-ai-corp/connect-marketplace-storefront:<tag>-sf-<sha>` (from the storefront fork at the `STOREFRONT_REF` variable, default `main`; its pages are prerendered against the live API), copies `compose.yml`, `Caddyfile` and `deploy.sh` to the server, and runs the deploy. Migrations run when the container starts. To redeploy any ref, run the workflow by hand.

The workflow needs these settings:
- secret `MARKETPLACE_SSH_KEY` — the `deploy` user's private key;
- secret `MARKETPLACE_KNOWN_HOSTS` — the server's host key;
- variable `MARKETPLACE_HOST` — the server address;
- secret `SPREE_PUBLISHABLE_KEY` — the store's publishable API key named "Connect Market storefront".

## Connect Cloud

`.github/workflows/connect-cloud-deploy.yml` builds both images, tags them with the commit (no `latest`), releases the Rails container and waits for `/up`, then releases the storefront and checks `/`, `/up` and `/api/v3/store`. Run it by hand from the Actions tab, or with `gh workflow run connect-cloud-deploy.yml`. `deploy/connect-market/cloud/release.py` makes the platform API calls.

Settings:
- secret `CONNECT_CLOUD_API_KEY` in the GitHub environment `connect-cloud`, which only `main` can use, so start the workflow from `main`. Create the key for our two containers only (`resources`), with the operations `containers.get`, `containers.set_env` and `containers.deploy`;
- repository secrets `CLOUD_DATABASE_URL`, `CLOUD_S3_SECRET_ACCESS_KEY`, `SPREE_PUBLISHABLE_KEY`, plus the Rails keys of `connect-deploy.yml`;
- variables `CLOUD_API_URL`, `CLOUD_SPREE_HOST`, `CLOUD_WEB_CONTAINER_ID`, `CLOUD_STOREFRONT_CONTAINER_ID`, `CLOUD_S3_*`, `CONNECT_ID_ISSUER`, `CONNECT_ID_CLIENT_ID`, `ADMIN_EMAIL`;
- optional `CLOUD_CDN_HOST`, `CLOUD_STOREFRONT_API_URL`, `CONNECT_BUYER_OAUTH_CLIENT_IDS`.

Background jobs (Solid Queue) stay off: `CLOUD_SOLID_QUEUE_IN_PUMA` defaults to `false`. A second copy of the app must not run payouts and webhooks twice, so set it to `true` only on the one copy that runs them.

## Upstream

Upstream Spree is merged into `main` with the `sync-marketplace` Claude Code skill. Every Monday, `connect-upstream-check.yml` opens an issue when `main` falls behind. It also switches off upstream workflows, because only `connect-*.yml` run in this fork.

## Connect ID

Everyone signs in through Connect ID (Zitadel), client `cnt-market-web` in the `connect` project, issuer `https://login.cnt.me`. Design: `docs/plans/connect-market-connect-id-sign-in.md`.

| Who | Callback | First sign-in |
| --- | --- | --- |
| Staff | `/api/v3/admin/auth/callback/zitadel` | links to an invited admin with the same verified email |
| Sellers | `/api/v3/seller/auth/connect_id/callback` | links to an invited seller member with the same verified email |
| Customers | `/auth/connect-id/callback` (storefront) | creates the customer |

- Connect ID accounts are matched by `sub`. Email is optional: a customer without a verified email gets `<sub>@no-email.id.cnt.me`, and no mail goes to it.
- With `CONNECT_ID_PASSWORD_LOGIN=false` (a repository variable), password sign-in, registration and password resets are closed everywhere.
- Connect ID test accounts can sign in. Customers created from them carry `metadata.connect_id_test_account = true`.

Break-glass if Connect ID is down: on the server, set a password with `docker compose exec web bin/rails runner`, set the variable `CONNECT_ID_PASSWORD_LOGIN=true`, and redeploy. Switch it back afterwards.

## AI agents (MCP) for staff

The back office has an MCP server at `https://market.cnt.me/api/v3/admin/mcp`. An agent acts for the person who approves it, with that person's permissions.

1. In the admin dashboard open Settings → AI agents and register the client (for Claude Code pick the Claude Code preset). Copy its client ID.
2. Connect: `claude mcp add --transport http --client-id <client-id> --callback-port 3118 connect-market https://market.cnt.me/api/v3/admin/mcp`
3. In Claude Code run `/mcp`, choose connect-market and authenticate. The browser opens; sign in with Connect ID if asked, then approve.

Approving needs a staff role with the `write_oauth_applications` permission. Tokens last two hours and refresh automatically.

## Backups

- `.github/workflows/connect-backup.yml` runs every day at 01:17 UTC. It dumps the production database, encrypts the dump with age and uploads it to the backup bucket.
- A second job downloads the stored copy and restores it into an empty PostgreSQL 18 container, then checks the tables, migrations and store rows.
- The newest 7 copies are always kept. Older copies are deleted after 30 days.
- Repository variables: `BACKUP_S3_ENDPOINT`, `BACKUP_S3_REGION`, `BACKUP_S3_BUCKET`, `BACKUP_S3_ACCESS_KEY_ID`, `BACKUP_AGE_RECIPIENT`. Secrets: `BACKUP_S3_SECRET_ACCESS_KEY`, `BACKUP_AGE_IDENTITY`, and the deploy SSH secrets.
- To run it by hand, open Actions, choose "Connect Market database backup" and press Run workflow.
- Uploaded files (product images and other uploads) are not part of this backup.
- The workflow is temporary. Remove it once the database runs on a platform with its own scheduled backups.
