#!/usr/bin/env bash
set -euo pipefail
export COMPOSE_PROJECT_NAME="ksdrill$(openssl rand -hex 6)"
export COMPOSE_FILE=compose.production.yaml:compose.sentinel.yaml
export POSTGRES_PASSWORD=$(openssl rand -hex 16) ADMIN_PASSWORD=$(openssl rand -hex 16)
export SECRET_KEY_BASE=$(openssl rand -hex 64) GRAFANA_PASSWORD=$(openssl rand -hex 16)
export KIQSIDE_PORT=0 KIQSIDE_STORAGE=redis KIQSIDE_IMAGE=kiqside-host:local
trap 'docker compose down -v' EXIT
docker compose up -d --no-build --wait --wait-timeout 180 replica worker web
docker compose exec -T redis redis-cli set drill before | grep -qx OK
for _ in {1..30}; do
  if docker compose exec -T replica redis-cli get drill | grep -qx before; then break; fi
  sleep 1
done
docker compose exec -T replica redis-cli get drill | grep -qx before
docker compose stop redis
for _ in {1..60}; do
  if docker compose exec -T replica redis-cli info replication | grep -q role:master &&
    docker compose exec -T worker wget -qO- http://127.0.0.1:4000/health | grep -q '"ok"' &&
    docker compose exec -T web wget -qO- http://127.0.0.1:4000/health | grep -q '"ok"'; then
    docker compose exec -T replica redis-cli get drill | grep -qx before
    echo 'Sentinel promoted the replica and both host roles reconnected'
    exit 0
  fi
  sleep 1
done
exit 1
