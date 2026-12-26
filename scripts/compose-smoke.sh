#!/usr/bin/env bash
set -euo pipefail
base="http://127.0.0.1:${KIQSIDE_PORT:-4000}"
creds="admin:${ADMIN_PASSWORD:-local-example-only}"
curl -fsS "$base/health" | grep -q '"ok"'
test "$(curl -s -o /dev/null -w '%{http_code}' "$base/")" = 401
html=$(curl -fsS -u "$creds" "$base/")
grep -q 'data-phx-session' <<<"$html"
for asset in phoenix.min.js phoenix_live_view.min.js connect.js manifest.webmanifest; do
  curl -fsS "$base/assets/$asset" -o /dev/null
done
request_probe() {
  curl -sS -u "$creds" -H 'X-Kiqside-Client: api' "$@"
}
request_probe -f "$base/openapi.json" | python3 -c 'import sys,json; assert "/jobs" in json.load(sys.stdin)["paths"]'
request_probe -f "$base/stats" | python3 -c 'import sys,json; assert "queues" in json.load(sys.stdin)'
job=$(request_probe -f -X POST "$base/jobs")
id=$(python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])' <<<"$job")
for i in {1..30}; do
  response=$(request_probe "$base/jobs/$id")
  if [[ "$response" == *'"probe"'* ]]; then break; fi
  sleep 1
done
python3 -c 'import json,sys; assert json.loads(sys.argv[1])["probe"]==json.loads(sys.argv[2])["probe"]' "$job" "$response"
curl -fsS "$base/metrics" | grep -q 'kiqside_jobs_total{[^}]*outcome="ack"'
echo "Outbox job $id completed"

grafana="http://127.0.0.1:${GRAFANA_PORT:-3000}"
grafana_creds="admin:${GRAFANA_PASSWORD:-local-example-only}"
# The health endpoint can be ready while provisioning is still running.
for i in {1..45}; do
  if curl -fs -u "$grafana_creds" "$grafana/api/dashboards/uid/kiqside-queues" -o /dev/null; then break; fi
  if ((i == 45)); then echo "Grafana did not provision the dashboard" >&2; exit 1; fi
  sleep 1
done
# Allow two scrape intervals after the worker is recreated.
for i in {1..35}; do
  if curl -fsS -u "$grafana_creds" -G \
    "$grafana/api/datasources/proxy/uid/kiqside-prometheus/api/v1/query" \
    --data-urlencode 'query=up{job="kiqside"}' |
    python3 -c 'import sys,json; sys.exit(not any(r["value"][1]=="1" for r in json.load(sys.stdin)["data"]["result"]))'; then
    echo "Grafana dashboard and Prometheus target are ready"
    exit 0
  fi
  sleep 1
done
echo "Grafana could not confirm a healthy Kiqside scrape" >&2
exit 1
