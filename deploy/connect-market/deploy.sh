#!/usr/bin/env bash
# Runs on the server: switches Connect Market to a pair of images and waits
# until Rails and the storefront answer. The entrypoint migrates the database
# on start.
#
#   ./deploy.sh ghcr.io/cnt-ai-corp/connect-marketplace:market-v1.0.0 \
#               ghcr.io/cnt-ai-corp/connect-marketplace-storefront:market-v1.0.0
set -euo pipefail

cd "$(dirname "$0")"
image="${1:?usage: deploy.sh <rails image> <storefront image>}"
storefront_image="${2:?usage: deploy.sh <rails image> <storefront image>}"

set_env() {
  if grep -q "^$1=" .env; then
    sed -i "s|^$1=.*|$1=$2|" .env
  else
    echo "$1=$2" >> .env
  fi
}
set_env CONNECT_MARKET_IMAGE "$image"
set_env STOREFRONT_IMAGE "$storefront_image"

docker compose pull web storefront
docker compose up -d --remove-orphans

healthy() {
  [ "$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q "$1")")" = "healthy" ]
}

for _ in $(seq 1 60); do
  if healthy web && healthy storefront; then
    echo "Connect Market is up on ${image} and ${storefront_image}"
    docker image prune -f >/dev/null
    exit 0
  fi
  sleep 5
done

echo "Connect Market did not become healthy" >&2
docker compose logs --tail 100 web storefront >&2
exit 1
