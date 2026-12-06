#!/usr/bin/env bash
# Runs this app's specs on the Connect Market VPS in Ruby 4 (the local Ruby is
# older). Each caller passes its own id so runs never share a folder, a
# database or a container. The VPS also serves production, so runs queue
# behind one lock and the test container is capped in memory.
#
#   deploy/connect-market/server/script/vps-rspec.sh <id> [spec paths...]
#   deploy/connect-market/server/script/vps-rspec.sh r1 spec/models/connect_market
#
# Prints the RSpec summary and failures. Exit code is RSpec's.
set -euo pipefail

id="${1:?usage: vps-rspec.sh <id> [spec paths...]}"
shift
[[ "$id" =~ ^[a-z0-9-]+$ ]] || { echo "id must be lowercase letters, digits or dashes" >&2; exit 2; }

repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
remote="/root/ci-${id}"

ssh marketplace "mkdir -p ${remote}"
rsync -az --delete \
  --exclude node_modules --exclude 'spree/*/spec' --exclude 'spree/providers/*/spec' \
  --exclude 'deploy/connect-market/server/log' --exclude 'deploy/connect-market/server/tmp' \
  "${repo}/spree" "${repo}/deploy" "marketplace:${remote}/"

ssh marketplace bash -s -- "$id" "$remote" "$@" <<'REMOTE'
set -uo pipefail
id="$1"; remote="$2"; shift 2
exec 9>/root/ci.lock
echo "waiting for the spec lock…" >&2
flock 9
image=cm-ci-ruby:4.0.10
if ! docker image inspect "$image" >/dev/null 2>&1; then
  printf 'FROM ruby:4.0.10-slim\nRUN apt-get update -qq && apt-get install -y -qq build-essential git libpq-dev libyaml-dev pkg-config zlib1g-dev libvips && rm -rf /var/lib/apt/lists/*\n' \
    | docker build -q -t "$image" - >/dev/null
fi
net="cm-ci-${id}"; pg="cm-ci-pg-${id}"
docker network create "$net" >/dev/null 2>&1 || true
docker rm -f "$pg" >/dev/null 2>&1 || true
docker run -d -m 512m --name "$pg" --network "$net" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18-alpine >/dev/null
sleep 6
docker run --rm -m 1500m --network "$net" -v "${remote}:/src" -v cm-ci-bundle:/usr/local/bundle \
  -w /src/deploy/connect-market/server \
  -e RAILS_ENV=test -e "DATABASE_URL=postgres://postgres@${pg}:5432/cm_test" -e SPREE_HOST=market.test \
  -e CONNECT_ID_ISSUER=https://login.cnt.test -e CONNECT_ID_CLIENT_ID=client-test -e CONNECT_ID_CLIENT_SECRET=secret-test \
  -e CONNECT_ID_PASSWORD_LOGIN=false -e SECRET_KEY_BASE=test \
  "$image" sh -c "bundle install -j4 --quiet && bin/rails db:create db:migrate >/dev/null && bundle exec rspec $*" 2>&1 \
  | grep -vE 'warning:|^\s+# /usr/local'
status=${PIPESTATUS[0]}
docker rm -f "$pg" >/dev/null 2>&1
docker network rm "$net" >/dev/null 2>&1
exit "$status"
REMOTE
