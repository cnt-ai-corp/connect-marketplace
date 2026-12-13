# T24 — Daily encrypted database backup

Read `README.md` in this folder first.

## Goal

Every day a GitHub Actions workflow takes a dump of the production database, encrypts it, stores it outside the server and proves that the stored copy restores.

## Context

- The workflow reaches the server the same way as `.github/workflows/connect-deploy.yml`: user `deploy`, secrets `MARKETPLACE_SSH_KEY` and `MARKETPLACE_KNOWN_HOSTS`, variable `MARKETPLACE_HOST`. Copy its "Set up SSH" step.
- The database container is `connect-market-postgres-1` (PostgreSQL 18), database and role `connect_market`.
- This repository is public, so **the workflow logs are public**. Never print rows, file contents, secrets or the dump. Never use `actions/upload-artifact`. Never use `set -x`.
- The storage is a separate closed S3 bucket, reached only through the S3 API with the `aws` CLI (already on `ubuntu-latest`) and `--endpoint-url`. No provider name or address appears in the code: the bucket will move to another provider and only the settings will change.
- The orchestrator creates these repository settings before the first run. Variables: `BACKUP_S3_ENDPOINT`, `BACKUP_S3_REGION`, `BACKUP_S3_BUCKET`, `BACKUP_S3_ACCESS_KEY_ID`, `BACKUP_AGE_RECIPIENT` (age public key). Secrets: `BACKUP_S3_SECRET_ACCESS_KEY`, `BACKUP_AGE_IDENTITY` (age private key).
- The workflow is a bridge: it goes away when the database moves to a platform with its own scheduled backups.

## You own these files

Create:
- `.github/workflows/connect-backup.yml`
- `deploy/connect-market/backup/backup.sh`
- `deploy/connect-market/backup/verify.sh`
- `deploy/connect-market/backup/test.sh`

Edit:
- `deploy/connect-market/README.md`: one new section, `## Backups`, at most 12 lines.

## Steps

1. `backup.sh` (bash, `set -euo pipefail`, `umask 077`):
   - Requires the environment variables `HOST`, `AGE_RECIPIENT`, `S3_ENDPOINT`, `S3_BUCKET`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_DEFAULT_REGION`. Fail with a clear message when one is missing.
   - File name: `connect-market-<UTC time as YYYYMMDDTHHMMSSZ>.dump.age`.
   - Run over SSH: `docker exec connect-market-postgres-1 pg_dump -U connect_market -d connect_market -Fc --no-owner --no-acl`. Pipe it straight into `age -r "$AGE_RECIPIENT"`. The plain dump never touches a disk.
   - Fail when the encrypted file is smaller than 100 KB.
   - Upload with `aws s3 cp --only-show-errors --endpoint-url "$S3_ENDPOINT"`. The keys come from the environment, never from arguments. Set `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` and `AWS_RESPONSE_CHECKSUM_VALIDATION=when_required`, because not every S3 provider accepts the newer checksums.
   - After the upload, read the object's size with `aws s3api head-object` and fail when it differs from the local size.
   - Print only the file name and its size. When `GITHUB_OUTPUT` is set, append `file=<name>` to it.
   - Only after a successful upload, list the bucket (`aws s3api list-objects-v2`) and delete files that match `^connect-market-[0-9]{8}T[0-9]{6}Z\.dump\.age$` and are older than 30 days by the time in the name. Always keep the newest 7, whatever their age. Never delete any other name.
2. `verify.sh <file>`:
   - Requires `AGE_IDENTITY`, the same S3 variables as `backup.sh`, and `PG_CONTAINER`: the id of a running, empty PostgreSQL 18 container.
   - Download the file from storage (not the local copy) and pipe `age -d` into `docker exec -i "$PG_CONTAINER" pg_restore -U postgres --exit-on-error --single-transaction --no-owner --no-acl -d restore_check`, after creating the database `restore_check`. Give the identity to age through a file descriptor, never as an argument.
   - `createdb`, `pg_restore` and `psql` all run inside that container, because the runner's client may be older.
   - Fail unless the copy has at least 200 tables in `public`, at least 343 rows in `schema_migrations` and at least 1 row in `spree_stores`. Print only these three numbers.
3. `connect-backup.yml`:
   - `on`: `schedule` at `17 1 * * *` and `workflow_dispatch`. `permissions: contents: read`. `concurrency` group `connect-market-backup`, `cancel-in-progress: false`. `timeout-minutes: 20`.
   - Two jobs. `backup` runs `backup.sh` and exposes `file`. `verify` needs `backup`, has a `postgres:18` service with a health check, passes `${{ job.services.postgres.id }}` as `PG_CONTAINER`, and runs `verify.sh`. Only `verify` gets `BACKUP_AGE_IDENTITY`; only `backup` gets the SSH key.
   - Install age with `sudo apt-get install -y age`.
4. `test.sh` runs offline with stub `ssh`, `aws` and `age` placed first in `PATH`. See the tests below.
5. README section: what is backed up, when, where the keys are (names only), how long copies are kept, how to run it by hand, and that uploaded files are not part of it.

## Tests (`test.sh`)

1. A missing variable stops `backup.sh` with a non-zero code before `ssh` is called.
2. A failing `ssh` stops it with a non-zero code, and nothing is uploaded or deleted.
3. A dump that is too small is not uploaded.
4. A failed upload deletes nothing.
5. With 10 copies, 5 of them older than 30 days, only 3 of the old ones are deleted, so the newest 7 stay.
6. A file with any other name is never deleted.
7. The S3 secret key never appears in the recorded arguments of any stub.

## Acceptance

- `bash deploy/connect-market/backup/test.sh` ends with `7 passed` and code 0. It must also pass on macOS bash 3.2.
- `shellcheck deploy/connect-market/backup/*.sh` is clean (Docker image `koalaman/shellcheck:stable` if the tool is missing).
- The workflow parses as YAML.
- `git status` shows only the files listed above.

## Forbidden

- Editing `connect-deploy.yml`, `compose.yml`, anything in `spree/` or `packages/`.
- Connecting to the server, calling any S3 storage, reading or setting GitHub secrets, running the workflow.
- Committing or pushing.

## Report

List the files, paste the output of both checks, and name every decision this brief did not cover and everything left undone.
