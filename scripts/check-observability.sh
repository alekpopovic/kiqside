#!/usr/bin/env bash
# Build the host first. Probe logs and traces in a disposable Compose project.
set -euo pipefail
export COMPOSE_FILE=compose.production.yaml:compose.observability.yaml COMPOSE_PROFILES=observability
export COMPOSE_PROJECT_NAME=ksverify$(openssl rand -hex 6)
export KIQSIDE_PORT=${VERIFY_PORT:-14875} GRAFANA_PORT=${VERIFY_GRAFANA_PORT:-13875}
export ADMIN_PASSWORD=$(openssl rand -hex 32) GRAFANA_PASSWORD=$(openssl rand -hex 32)
export POSTGRES_PASSWORD=$(openssl rand -hex 32) SECRET_KEY_BASE=$(openssl rand -hex 64)
export ALERTMANAGER_CONFIG=./deploy/monitoring/alertmanager.yml
unset KIQSIDE_USERS KIQSIDE_API_KEYS KIQSIDE_SCOPES KIQSIDE_TENANTS KIQSIDE_TENANT_QUOTAS ADMIN_TOTP
trap 'docker compose down -v' EXIT
docker compose up --no-build --wait --wait-timeout 160 -d
report=$(bash scripts/compose-smoke.sh)
job=$(awk '/^Outbox job/{print $3}' <<<"$report")
[[ $job =~ ^[A-Za-z0-9_-]+$ ]]
proxy="http://127.0.0.1:$GRAFANA_PORT/api/datasources/proxy/uid"
for _ in {1..45};do
  if curl -fs -u "admin:$GRAFANA_PASSWORD" -G "$proxy/kiqside-loki/loki/api/v1/query_range" \
    --data-urlencode "query={service_name=\"kiqside\"} |= \"$job\"" | grep -qF "$job" &&
    curl -fs -u "admin:$GRAFANA_PASSWORD" -G "$proxy/kiqside-tempo/api/search" \
      --data-urlencode 'q={name="kiqside.perform"}' | python3 -c 'import json,sys;sys.exit(not json.load(sys.stdin)["traces"])';then
      echo "Verified probe outcome in Loki and worker span in Tempo"
      exit 0
  fi
  sleep 2
done
docker compose ps
exit 1
