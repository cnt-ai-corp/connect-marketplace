#!/usr/bin/env bash
# Runs on the server: switches Connect Market to an image and waits until
# Rails answers. The entrypoint migrates the database on start.
#
#   ./deploy.sh ghcr.io/cnt-ai-corp/connect-marketplace:market-v1.0.0
set -euo pipefail

cd "$(dirname "$0")"
image="${1:?usage: deploy.sh <image>}"

if grep -q '^CONNECT_MARKET_IMAGE=' .env; then
  sed -i "s|^CONNECT_MARKET_IMAGE=.*|CONNECT_MARKET_IMAGE=${image}|" .env
else
  echo "CONNECT_MARKET_IMAGE=${image}" >> .env
fi

docker compose pull web
docker compose up -d --remove-orphans

for _ in $(seq 1 60); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web)")
  if [ "$status" = "healthy" ]; then
    echo "Connect Market is up on ${image}"
    docker image prune -f >/dev/null
    exit 0
  fi
  sleep 5
done

echo "web did not become healthy" >&2
docker compose logs --tail 100 web >&2
exit 1
