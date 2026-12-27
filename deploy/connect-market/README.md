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
- `cloud/release.py` — makes the Connect Cloud API calls of a release.

## Where it runs

Connect Market runs on Connect Cloud (`https://my.launch.cnt.me`), since 14 December 2026:

| What | Where |
| --- | --- |
| Rails, with background jobs inside Puma | container `market-web`, port 3000 |
| Storefront | container `market-storefront`, port 3001 |
| Database | Connect Postgres 17 `market`, locale `en-US` |
| Uploaded files | Connect Object Storage bucket `connect-market`, CDN `cdn.market.cnt.me` |

- `market.cnt.me` sends `/api/v3`, `/dashboard`, `/sellers`, `/rails`, `/oauth`, `/.well-known`, `/jobs`, `/assets` and `/up` to Rails, and every other path to the storefront. These are plain prefixes: `/uploads` also goes to Rails. Do not give a storefront page a name that starts with one of them.
- DNS: bunny.net zone `cnt.me`, A record `market`.
- The CDN address serves files only. An edge rule on its bunny.net pull zone blocks every path except `/rails/active_storage/` and `/assets/`. Add a new file path to that rule before using it.
- Health checks are set on the containers, not in this repository. Rails: path `/up`, start period 45 s. Storefront: command `wget -qO /dev/null http://127.0.0.1:3001/favicon.ico`, because `localhost` means IPv6 in that image and the storefront listens on IPv4.
- The platform copies the database every night and keeps each copy for 14 days. `databases.backup_now` makes one at once.

## Releasing

Run the workflow from `main`:

```bash
gh workflow run connect-cloud-deploy.yml -R cnt-ai-corp/connect-marketplace --ref main
```

`.github/workflows/connect-cloud-deploy.yml` builds both images, tags them with the commit (no `latest`), releases the Rails container and waits for `/up`, then releases the storefront and checks `/`, `/up` and `/api/v3/store`. Migrations run when the Rails container starts. The old container keeps serving until the new one is healthy. Publishing a GitHub Release does not deploy.

Settings:
- secret `CONNECT_CLOUD_API_KEY` in the GitHub environment `connect-cloud`, which only `main` can use. Create the key for our two containers only (`resources`), with the operations `containers.get`, `containers.set_env` and `containers.deploy`. The current key ends on 14 December 2027;
- repository secrets `CLOUD_DATABASE_URL`, `CLOUD_S3_SECRET_ACCESS_KEY`, `SPREE_PUBLISHABLE_KEY` (the store's publishable API key named "Connect Market storefront"), `SECRET_KEY_BASE`, `JWT_SECRET_KEY`, `ACTIVE_RECORD_ENCRYPTION_*`, `CONNECT_ID_CLIENT_SECRET`, `ADMIN_PASSWORD`;
- variables `CLOUD_API_URL`, `CLOUD_SPREE_HOST`, `CLOUD_WEB_CONTAINER_ID`, `CLOUD_STOREFRONT_CONTAINER_ID`, `CLOUD_S3_*`, `CONNECT_ID_ISSUER`, `CONNECT_ID_CLIENT_ID`, `ADMIN_EMAIL`;
- `CLOUD_SOLID_QUEUE_IN_PUMA` is `true`: without it payouts, webhooks and other background jobs stop. Keep it `true` on one copy of the app only;
- `CLOUD_STOREFRONT_API_URL` is the internal address of Rails, `http://market-web:3000`;
- optional `CLOUD_CDN_HOST`, `CONNECT_BUYER_OAUTH_CLIENT_IDS`.

A new database password (`databases.reset_password`, or `containers.link` with `url` or `password`) disconnects the app until `CLOUD_DATABASE_URL` is updated and released.

## Workflow runners

Our workflows run on Ubicloud: `ubicloud-standard-4` for specs, image builds and packages, `ubicloud-standard-2` for the rest. If Ubicloud is down, set the repository variables `CI_RUNNER` and `CI_RUNNER_LIGHT` to a Lizard label, for example `lizard-medium-ubuntu-2404`, and delete them afterwards.

## Way back

The old RepoCloud server is gone. If a release is bad, roll the container back in Connect Cloud (`deployments.rollback`). If data is lost, restore the `market` database from a nightly backup: they are kept for 14 days.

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

Break-glass if Connect ID is down: put a new password into a variable of the `market-web` container (Connect Cloud page or `containers.set_env`), restart it, and set the password with `bin/rails runner` through `commands.run`, reading it from `ENV`: the text of a command is kept in a log. Remove the variable afterwards. Then set the variable `CONNECT_ID_PASSWORD_LOGIN=true`, and redeploy. Switch it back afterwards.

## AI agents (MCP) for staff

The back office has an MCP server at `https://market.cnt.me/api/v3/admin/mcp`. An agent acts for the person who approves it, with that person's permissions.

1. In the admin dashboard open Settings → AI agents and register the client (for Claude Code pick the Claude Code preset). Copy its client ID.
2. Connect: `claude mcp add --transport http --client-id <client-id> --callback-port 3118 connect-market https://market.cnt.me/api/v3/admin/mcp`
3. In Claude Code run `/mcp`, choose connect-market and authenticate. The browser opens; sign in with Connect ID if asked, then approve.

Approving needs a staff role with the `write_oauth_applications` permission. Tokens last two hours and refresh automatically.

## Backups

- The database is copied by Connect Cloud, see "Where it runs". The way back was tested on 14 December 2026: a downloaded copy restored into PostgreSQL 18 matched the live database.
- Uploaded files are not part of the database copies.
- Encrypted copies of the old server's database, made before the move, stay in the bunny.net zone `connect-market-backups`.
