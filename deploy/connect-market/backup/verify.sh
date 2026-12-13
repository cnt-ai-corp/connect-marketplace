#!/usr/bin/env bash
# Downloads one stored copy from S3, restores it into a fresh PostgreSQL 18
# container and checks that the data is there. Usage: verify.sh <file-name>
set -euo pipefail
umask 077

if [ "$#" -ne 1 ]; then
  echo "usage: verify.sh <file-name>" >&2
  exit 1
fi
name=$1
if ! grep -Eq '^connect-market-[0-9]{8}T[0-9]{6}Z\.dump\.age$' <<< "$name"; then
  echo "verify: not a backup file name" >&2
  exit 1
fi

missing=""
for var in AGE_IDENTITY PG_CONTAINER S3_ENDPOINT S3_BUCKET AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_DEFAULT_REGION; do
  eval "value=\${$var:-}"
  if [ -z "$value" ]; then
    missing="$missing $var"
  fi
done
if [ -n "$missing" ]; then
  echo "verify: missing environment variables:$missing" >&2
  exit 1
fi

export AWS_REQUEST_CHECKSUM_CALCULATION=when_required
export AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

# The identity reaches age through file descriptor 3, never as an argument.
docker exec "$PG_CONTAINER" createdb -U postgres restore_check

aws s3 cp --only-show-errors --endpoint-url "$S3_ENDPOINT" "s3://$S3_BUCKET/$name" - \
  | age -d -i /dev/fd/3 3< <(printf '%s\n' "$AGE_IDENTITY") \
  | docker exec -i "$PG_CONTAINER" pg_restore -U postgres --exit-on-error --single-transaction \
      --no-owner --no-acl -d restore_check

tables=$(docker exec "$PG_CONTAINER" psql -U postgres -d restore_check -tAX \
  -c "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")
migrations=$(docker exec "$PG_CONTAINER" psql -U postgres -d restore_check -tAX \
  -c "SELECT count(*) FROM schema_migrations")
stores=$(docker exec "$PG_CONTAINER" psql -U postgres -d restore_check -tAX \
  -c "SELECT count(*) FROM spree_stores")

if [ "$tables" -lt 200 ] || [ "$migrations" -lt 343 ] || [ "$stores" -lt 1 ]; then
  echo "verify: restore check failed (tables=$tables schema_migrations=$migrations spree_stores=$stores)" >&2
  exit 1
fi
echo "verify: restore check passed (tables=$tables schema_migrations=$migrations spree_stores=$stores)"
