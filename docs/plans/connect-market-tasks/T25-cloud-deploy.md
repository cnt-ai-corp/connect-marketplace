# T25 — Deploy to the container platform from CI

Read `README.md` in this folder first.

## Goal

A GitHub Actions workflow builds both images and releases them to two existing containers through the platform's REST API. The current workflow `connect-deploy.yml` keeps working unchanged.

## Platform API (follow it exactly)

Base URL in `CLOUD_API_URL` (for example `https://host`), every call with `Authorization: Bearer <CLOUD_API_KEY>` and JSON bodies.

- `GET /api/v1/containers/{id}` → `{ "state": "deploying" | "running" | "stopped" | "failed" | …, "failureCode": … }`
- `POST /api/v1/containers/{id}/env`, body `{ "set": { "NAME": "value" } }` → `{ "keys": [...], "restart_required": true }`. Applied by the next deploy.
- `POST /api/v1/containers/{id}/deploy`, body `{ "image": "ghcr.io/…:tag" }`. Allowed in `running`, `stopped` or `failed`.

This repository is public, so **the workflow logs are public**. Never print a value, a response body, a container log or the key. Names of variables, `state`, `failureCode` and HTTP status codes may be printed.

## You own these files

Create:
- `.github/workflows/connect-cloud-deploy.yml`
- `deploy/connect-market/cloud/release.py`
- `deploy/connect-market/cloud/test_release.py`

Edit:
- `deploy/connect-market/README.md`: one new section, `## Connect Cloud`, at most 15 lines.

## Steps

1. `release.py` (Python 3.9+, standard library only):
   - Reads from the environment: `CLOUD_API_URL`, `CLOUD_API_KEY`, `CONTAINER_ID`, `IMAGE`, `ENV_REQUIRED` and `ENV_OPTIONAL` (names separated by spaces).
   - Takes the value of every listed name from its own environment. A missing or empty required name stops the script before any request, and the message lists the names. An empty optional name is skipped, not sent.
   - Refuses a `CLOUD_API_URL` that does not start with `https://`, unless the host is `127.0.0.1`.
   - Order: `GET` the container; if it is `deploying`, wait until it is not; `POST env`; `POST deploy`; poll `GET` every 5 seconds.
   - Success only when the state is `running` after this deploy. The first poll may still show the old `running`, so wait until `deploying` was seen, or until the container answers `running` for 30 seconds in a row. `failed` or `stopped` ends with code 1 and prints `failureCode`. Time limit 15 minutes.
   - Retry `GET` on a network error or 5xx, up to 5 times in a row. Never retry a `POST` on its own: report it and stop.
   - The interval, the settling time and the time limit can be changed through function arguments, so tests run fast.
2. `connect-cloud-deploy.yml`, `workflow_dispatch` only, inputs `ref` (default `main`) and `storefront_ref` (optional, same default chain as `connect-deploy.yml`). `concurrency` group `connect-market-cloud-deploy`, `cancel-in-progress: false`. Copy the build steps from `connect-deploy.yml`. Jobs run in this order, because the storefront prerenders its pages against the live API:
   1. `build-web`: tag `sha-<short>`; do not push `latest`.
   2. `release-web`: runs `release.py`, then polls `https://<CLOUD_SPREE_HOST>/up` until it answers 200, for at most 5 minutes. `running` alone does not mean that Rails has booted.
   3. `build-storefront`: tag `cloud-<short main sha>-sf-<short storefront sha>`; do not push `latest`. Two places take the address `https://${{ vars.CLOUD_SPREE_HOST }}`: the build argument `SPREE_API_URL` and the line `NEXT_PUBLIC_SITE_URL` in the generated `.env.production`. The other two lines of that file stay as in `connect-deploy.yml`.
   4. `release-storefront`: runs `release.py`, then checks that `/`, `/up` and `/api/v3/store` on `CLOUD_SPREE_HOST` answer 200 (follow redirects), for at most 5 minutes. Print only the path and the status code.
3. Variables for web.
   - Required, from secrets: `SECRET_KEY_BASE`, `JWT_SECRET_KEY`, `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT`, `CONNECT_ID_CLIENT_SECRET`, `ADMIN_PASSWORD`; `DATABASE_URL` from the secret `CLOUD_DATABASE_URL`; `S3_SECRET_ACCESS_KEY` from the secret `CLOUD_S3_SECRET_ACCESS_KEY`.
   - Required, from variables: `SPREE_HOST` from `CLOUD_SPREE_HOST`; `S3_ENDPOINT`, `S3_REGION`, `S3_BUCKET`, `S3_ACCESS_KEY_ID` from `CLOUD_S3_…`; `CONNECT_ID_ISSUER`, `CONNECT_ID_CLIENT_ID`, `ADMIN_EMAIL`.
   - Required, fixed or with a default: `CONNECT_ID_PASSWORD_LOGIN` (`vars.CONNECT_ID_PASSWORD_LOGIN || 'false'`), `STORE_COUNTRY` (`RU`), `STORE_LOCALE` (`ru`), `CONNECT_STOREFRONT_URL` (`https://` + `CLOUD_SPREE_HOST`), `S3_FORCE_PATH_STYLE` (`true`), `SOLID_QUEUE_IN_PUMA` (`vars.CLOUD_SOLID_QUEUE_IN_PUMA || 'false'`), `RAILS_ASSUME_SSL` (`true`), `RAILS_FORCE_SSL` (`true`), `RAILS_LOG_TO_STDOUT` (`true`), `WEB_CONCURRENCY` (`1`), `RAILS_MAX_THREADS` (`5`), `SPREE_UPDATE_CHECK_DISABLED` (`true`), `SPREE_RATE_LIMIT_PER_KEY` (`3000`), `SPREE_RATE_LIMIT_LOGIN` (`120`), `SPREE_RATE_LIMIT_REFRESH` (`600`).
   - Optional: `CDN_HOST` from `CLOUD_CDN_HOST`, `CONNECT_BUYER_OAUTH_CLIENT_IDS`.
4. Variables for the storefront. Required: `SPREE_API_URL` (`vars.CLOUD_STOREFRONT_API_URL`, or `https://` + `CLOUD_SPREE_HOST` when it is not set), `SPREE_PUBLISHABLE_KEY` (secret), `NEXT_PUBLIC_SITE_URL` (`https://` + `CLOUD_SPREE_HOST`), `CONNECT_ID_ISSUER`, `CONNECT_ID_CLIENT_ID`.
5. Container ids come from the variables `CLOUD_WEB_CONTAINER_ID` and `CLOUD_STOREFRONT_CONTAINER_ID`, the key from the secret `CONNECT_CLOUD_API_KEY`, the base URL from `CLOUD_API_URL`. None of them exists yet; the orchestrator creates them.
6. README section: what the workflow does, the names of its settings, how to run it, and why background jobs are off by default (a second copy must not run payouts and webhooks twice).

## Tests (`python3 deploy/connect-market/cloud/test_release.py`, `unittest`, a local HTTP server as a stub)

1. A missing required name stops before any request and names the variable.
2. Order of calls: env before deploy; the env body holds exactly the listed names; an empty optional name is absent.
3. `deploying` then `running` → code 0.
4. An old `running` before `deploying` is not taken for success.
5. `failed` → code 1, and the output has the `failureCode`.
6. 502 on a poll is retried; 502 on `POST deploy` is not.
7. The time limit ends with code 1.
8. No value and no key appears in the output in any of these cases, including error responses that echo the request.
9. A plain `http://` address other than `127.0.0.1` is refused.

## Acceptance

- All tests pass with the system `python3`.
- The workflow parses as YAML, and every name passed to `release.py` is set in that step's `env`.
- `git status` shows only the files listed above.

## Forbidden

- Editing `connect-deploy.yml`, `compose.yml`, `deploy.sh`, anything in `spree/` or `packages/`.
- Calling the real platform, reading or setting GitHub secrets, running the workflow.
- Committing or pushing.

## Report

The files, the real output of the checks, every decision this brief did not cover, and everything left undone.
