#!/usr/bin/env bash
# Runs this app's specs in local Docker with Ruby 4 (the local Ruby is older).
# Each caller passes its own id, so runs never share a database or a container.
#
#   deploy/connect-market/server/script/local-rspec.sh <id> [spec paths...]
#   deploy/connect-market/server/script/local-rspec.sh r1 spec/models/connect_market
#
# Prints the RSpec summary and failures. Exit code is RSpec's.
set -euo pipefail

id="${1:?usage: local-rspec.sh <id> [spec paths...]}"
shift
[[ "$id" =~ ^[a-z0-9-]+$ ]] || { echo "id must be lowercase letters, digits or dashes" >&2; exit 2; }

repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
ruby="$(cat "${repo}/deploy/connect-market/server/.ruby-version")"
image="cm-ci-ruby:${ruby#ruby-}"
net="cm-ci-${id}"
pg="cm-ci-pg-${id}"
# Docker on a Mac behind a VPN often has no working DNS of its own.
dns="${CM_CI_DNS:-1.1.1.1}"

cleanup() {
  docker rm -f "$pg" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
}
mkdir -p "${repo}/deploy/connect-market/server/tmp" "${repo}/deploy/connect-market/server/log"
docker network create "$net" >/dev/null || { echo "id ${id} is already in use" >&2; exit 2; }
trap cleanup EXIT

# Built with run and commit: docker build looks the base image up online even when it is already here.
if ! docker image inspect "$image" >/dev/null 2>&1; then
  docker rm -f "${image/:/-}" >/dev/null 2>&1 || true
  docker run --dns "$dns" --name "${image/:/-}" "ruby:${ruby#ruby-}-slim" sh -c \
    'apt-get update -qq && apt-get install -y -qq build-essential git libpq-dev libyaml-dev pkg-config zlib1g-dev libvips && rm -rf /var/lib/apt/lists/*' >/dev/null
  docker commit "${image/:/-}" "$image" >/dev/null
  docker rm "${image/:/-}" >/dev/null
fi

# Gems come over the default network: the private one below has no way to look up rubygems.org.
docker run --rm --dns "$dns" -v "${repo}:/src:ro" -v cm-ci-bundle:/usr/local/bundle \
  -w /src/deploy/connect-market/server -e BUNDLE_FROZEN=true "$image" bundle install -j4 --quiet

docker run -d -m 512m --name "$pg" --network "$net" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18-alpine >/dev/null
for _ in $(seq 30); do
  docker exec "$pg" pg_isready -q -h 127.0.0.1 -U postgres && break
  sleep 1
done

# The repository is mounted read-only; logs, temporary files and uploads stay in the container.
docker run --rm -m 3g --network "$net" -v "${repo}:/src:ro" -v cm-ci-bundle:/usr/local/bundle \
  --tmpfs /src/deploy/connect-market/server/tmp --tmpfs /src/deploy/connect-market/server/log \
  -w /src/deploy/connect-market/server \
  -e RAILS_ENV=test -e "DATABASE_URL=postgres://postgres@${pg}:5432/cm_test" -e SPREE_HOST=market.test \
  -e CONNECT_ID_ISSUER=https://login.cnt.test -e CONNECT_ID_CLIENT_ID=client-test -e CONNECT_ID_CLIENT_SECRET=secret-test \
  -e CONNECT_ID_PASSWORD_LOGIN=false -e SECRET_KEY_BASE=test -e BUNDLE_FROZEN=true -e SCHEMA=/tmp/schema.rb \
  "$image" sh -c 'bin/rails db:create db:migrate >/dev/null && exec bundle exec rspec "$@"' rspec "$@" 2>&1 \
  | { grep -vE 'warning:|^\s+# /usr/local' || true; }
