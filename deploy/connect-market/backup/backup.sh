#!/usr/bin/env bash
# Takes one encrypted dump of the production database, uploads it to S3 and
# keeps the newest copies. Run by .github/workflows/connect-backup.yml.
set -euo pipefail
umask 077

missing=""
for var in HOST AGE_RECIPIENT S3_ENDPOINT S3_BUCKET AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_DEFAULT_REGION; do
  eval "value=\${$var:-}"
  if [ -z "$value" ]; then
    missing="$missing $var"
  fi
done
if [ -n "$missing" ]; then
  echo "backup: missing environment variables:$missing" >&2
  exit 1
fi

# Not every S3 provider accepts the newer checksums.
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required
export AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

name="connect-market-$(date -u +%Y%m%dT%H%M%SZ).dump.age"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
file="$work/$name"

# The plain dump is piped straight into age and never reaches a disk.
ssh "$HOST" "docker exec connect-market-postgres-1 pg_dump -U connect_market -d connect_market -Fc --no-owner --no-acl" \
  | age -r "$AGE_RECIPIENT" > "$file"

size=$(wc -c < "$file" | tr -d ' ')
if [ "$size" -lt 102400 ]; then
  echo "backup: $name is $size bytes, below the 100 KB minimum; not uploaded" >&2
  exit 1
fi

aws s3 cp --only-show-errors --endpoint-url "$S3_ENDPOINT" "$file" "s3://$S3_BUCKET/$name"

remote_size=$(aws s3api head-object --bucket "$S3_BUCKET" --key "$name" --endpoint-url "$S3_ENDPOINT" \
  --query ContentLength --output text)
if [ "$remote_size" != "$size" ]; then
  echo "backup: stored copy of $name has $remote_size bytes, expected $size" >&2
  exit 1
fi

echo "backup: $name ($size bytes) stored"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "file=$name" >> "$GITHUB_OUTPUT"
fi

# Only names in this exact format are ever candidates for deletion.
cutoff=$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=30)).strftime("%Y%m%dT%H%M%SZ"))')
if [ -z "$cutoff" ]; then
  echo "backup: could not compute the retention cutoff" >&2
  exit 1
fi

keys=$(aws s3api list-objects-v2 --bucket "$S3_BUCKET" --endpoint-url "$S3_ENDPOINT" \
  --query 'Contents[].Key' --output text)
printf '%s\n' "$keys" | tr '\t' '\n' \
  | { grep -E '^connect-market-[0-9]{8}T[0-9]{6}Z\.dump\.age$' || true; } \
  | sort -r > "$work/keys.txt"

# Names sort by time, newest first. The newest 7 always stay.
removed=0
index=0
while IFS= read -r key; do
  index=$((index + 1))
  if [ "$index" -le 7 ]; then
    continue
  fi
  stamp=${key#connect-market-}
  stamp=${stamp%.dump.age}
  if [[ "$stamp" < "$cutoff" ]]; then
    aws s3api delete-object --bucket "$S3_BUCKET" --key "$key" --endpoint-url "$S3_ENDPOINT" > /dev/null
    removed=$((removed + 1))
  fi
done < "$work/keys.txt"
echo "backup: removed $removed copies older than 30 days"
