#!/usr/bin/env bash
# Offline tests for backup.sh. Stub ssh, aws and age sit first in PATH and
# log their arguments, so no server or storage is ever reached.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stub_dir="$work/bin"
mkdir -p "$stub_dir"

cat > "$stub_dir/ssh" <<'EOF'
#!/bin/sh
printf 'ssh %s\n' "$*" >> "$STUB_LOG"
head -c "${STUB_DUMP_BYTES:-200000}" /dev/zero
exit "${STUB_SSH_RC:-0}"
EOF

cat > "$stub_dir/age" <<'EOF'
#!/bin/sh
printf 'age %s\n' "$*" >> "$STUB_LOG"
cat
EOF

cat > "$stub_dir/aws" <<'EOF'
#!/bin/sh
printf 'aws %s\n' "$*" >> "$STUB_LOG"
if [ -n "${AWS_SECRET_ACCESS_KEY:-}" ]; then
  echo 'aws env: secret present' >> "$STUB_LOG"
fi
case "$1 $2" in
  "s3 cp")
    if [ "${STUB_CP_RC:-0}" -ne 0 ]; then
      exit "$STUB_CP_RC"
    fi
    src=""
    dst=""
    for arg in "$@"; do
      src=$dst
      dst=$arg
    done
    mkdir -p "$STUB_REMOTE"
    cp "$src" "$STUB_REMOTE/${dst##*/}"
    ;;
  "s3api head-object")
    key=""
    prev=""
    for arg in "$@"; do
      if [ "$prev" = "--key" ]; then
        key=$arg
      fi
      prev=$arg
    done
    if [ -n "${STUB_HEAD_SIZE:-}" ]; then
      echo "$STUB_HEAD_SIZE"
    else
      wc -c < "$STUB_REMOTE/$key" | tr -d ' '
    fi
    ;;
  "s3api list-objects-v2")
    if [ -s "$STUB_LIST" ]; then
      tr '\n' '\t' < "$STUB_LIST"
      echo
    else
      echo None
    fi
    ;;
  "s3api delete-object")
    ;;
  *)
    echo "stub aws: unexpected call: $*" >&2
    exit 1
    ;;
esac
EOF

chmod 755 "$stub_dir/ssh" "$stub_dir/age" "$stub_dir/aws"

# Runs backup.sh with a full set of valid settings. Extra KEY=VALUE arguments
# override them. The result code is left in RC.
run_backup() {
  local dir=$1
  shift
  RC=0
  env -i PATH="$stub_dir:$PATH" HOME="$dir" \
    STUB_LOG="$dir/log" STUB_REMOTE="$dir/remote" STUB_LIST="$dir/list.txt" \
    HOST=deploy@example.test AGE_RECIPIENT=age1testrecipient \
    S3_ENDPOINT=https://storage.example.test S3_BUCKET=test-bucket \
    AWS_ACCESS_KEY_ID=test-key-id AWS_SECRET_ACCESS_KEY=test-secret-value \
    AWS_DEFAULT_REGION=test-region \
    "$@" bash "$here/backup.sh" > "$dir/output" 2>&1 || RC=$?
}

new_dir() {
  mkdir -p "$work/$1"
  : > "$work/$1/list.txt"
  echo "$work/$1"
}

# True when the stub log of DIR contains the fixed text TEXT.
logged() {
  grep -q -F -- "$2" "$1/log" 2>/dev/null
}

test_missing_variable_stops_before_ssh() {
  local d
  d=$(new_dir t1)
  run_backup "$d" HOST=
  [ "$RC" -ne 0 ] || return 1
  logged "$d" "ssh " && return 1
  return 0
}

test_failing_ssh_uploads_and_deletes_nothing() {
  local d
  d=$(new_dir t2)
  run_backup "$d" STUB_SSH_RC=255
  [ "$RC" -ne 0 ] || return 1
  logged "$d" "s3 cp" && return 1
  logged "$d" "delete-object" && return 1
  return 0
}

test_too_small_dump_is_not_uploaded() {
  local d control
  d=$(new_dir t3)
  run_backup "$d" STUB_DUMP_BYTES=1000
  [ "$RC" -ne 0 ] || return 1
  logged "$d" "s3 cp" && return 1

  # Control: the same path with a full-size dump does upload.
  control=$(new_dir t3-control)
  run_backup "$control" STUB_DUMP_BYTES=200000
  [ "$RC" -eq 0 ] || return 1
  logged "$control" "s3 cp" || return 1
  return 0
}

test_failed_upload_deletes_nothing() {
  local d
  d=$(new_dir t4)
  run_backup "$d" STUB_CP_RC=1
  [ "$RC" -ne 0 ] || return 1
  logged "$d" "delete-object" && return 1
  return 0
}

test_retention_keeps_newest_seven() {
  local d today i
  d=$(new_dir t5)
  today=$(date -u +%Y%m%d)
  {
    for i in 1 2 3 4 5; do
      echo "connect-market-${today}T1200${i}0Z.dump.age"
    done
    for i in 1 2 3 4 5; do
      echo "connect-market-20200101T0000${i}0Z.dump.age"
    done
  } > "$d/list.txt"

  run_backup "$d"
  [ "$RC" -eq 0 ] || return 1
  # Ten copies, newest seven kept: of the five old ones only the three
  # oldest go.
  [ "$(grep -c -F "delete-object" "$d/log")" -eq 3 ] || return 1
  logged "$d" "--key connect-market-20200101T000010Z.dump.age" || return 1
  logged "$d" "--key connect-market-20200101T000020Z.dump.age" || return 1
  logged "$d" "--key connect-market-20200101T000030Z.dump.age" || return 1
  logged "$d" "--key connect-market-20200101T000040Z.dump.age" && return 1
  logged "$d" "--key connect-market-20200101T000050Z.dump.age" && return 1
  logged "$d" "--key connect-market-${today}T120010Z.dump.age" && return 1
  return 0
}

test_other_names_are_never_deleted() {
  local d today i odd
  d=$(new_dir t6)
  today=$(date -u +%Y%m%d)
  {
    for i in 1 2 3 4 5 6 7; do
      echo "connect-market-${today}T1200${i}0Z.dump.age"
    done
    for i in 1 2 3 4 5 6 7 8; do
      echo "connect-market-20200101T0000${i}0Z.dump.age"
    done
    echo "notes.txt"
    echo "connect-market-20200101T000001Z.dump.age.part"
    echo "backup-20200101T000001Z.dump.age"
    echo "connect-market-2020-01-01.dump.age"
    echo "connect-market-20200101T000001Z.dump"
    echo "xconnect-market-20200101T000001Z.dump.age"
  } > "$d/list.txt"

  run_backup "$d"
  [ "$RC" -eq 0 ] || return 1
  [ "$(grep -c -F "delete-object" "$d/log")" -eq 8 ] || return 1
  for odd in notes.txt connect-market-20200101T000001Z.dump.age.part \
    backup-20200101T000001Z.dump.age connect-market-2020-01-01.dump.age \
    connect-market-20200101T000001Z.dump xconnect-market-20200101T000001Z.dump.age; do
    logged "$d" "delete-object" && grep -q -F -- "--key $odd" "$d/log" && return 1
  done
  return 0
}

test_secret_key_never_in_arguments() {
  local d
  local d today i
  d=$(new_dir t7)
  today=$(date -u +%Y%m%d)
  # Eight new copies and one old copy, so a deletion call is recorded too.
  for i in 1 2 3 4 5 6 7 8; do
    echo "connect-market-${today}T1200${i}0Z.dump.age"
  done > "$d/list.txt"
  echo "connect-market-20200101T000010Z.dump.age" >> "$d/list.txt"

  run_backup "$d"
  [ "$RC" -eq 0 ] || return 1
  logged "$d" "delete-object" || return 1
  # The secret must reach aws through the environment...
  logged "$d" "aws env: secret present" || return 1
  # ...and never through an argument or the printed output.
  grep -q -F "test-secret-value" "$d/log" && return 1
  grep -q -F "test-secret-value" "$d/output" && return 1
  return 0
}

test_size_mismatch_stops_before_cleanup() {
  local d today i
  d=$(new_dir t8)
  today=$(date -u +%Y%m%d)
  # Old copies are present, so a cleanup would show up as deletions.
  for i in 1 2 3 4 5 6 7 8; do
    echo "connect-market-${today}T1200${i}0Z.dump.age"
  done > "$d/list.txt"
  echo "connect-market-20200101T000010Z.dump.age" >> "$d/list.txt"

  run_backup "$d" STUB_HEAD_SIZE=1 "GITHUB_OUTPUT=$d/github_output"
  [ "$RC" -ne 0 ] || return 1
  logged "$d" "delete-object" && return 1
  grep -q -F "file=" "$d/github_output" 2>/dev/null && return 1
  return 0
}

passed=0
failed=0
for test_name in \
  test_missing_variable_stops_before_ssh \
  test_failing_ssh_uploads_and_deletes_nothing \
  test_too_small_dump_is_not_uploaded \
  test_failed_upload_deletes_nothing \
  test_retention_keeps_newest_seven \
  test_other_names_are_never_deleted \
  test_secret_key_never_in_arguments \
  test_size_mismatch_stops_before_cleanup; do
  if $test_name; then
    passed=$((passed + 1))
    echo "ok - $test_name"
  else
    failed=$((failed + 1))
    echo "not ok - $test_name"
  fi
done

if [ "$failed" -gt 0 ]; then
  echo "$failed failed"
  echo "$passed passed"
  exit 1
fi
echo "$passed passed"
