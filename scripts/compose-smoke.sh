#!/usr/bin/env bash
set -euo pipefail
base="http://127.0.0.1:${KIQSIDE_PORT:-4000}"
creds="admin:${ADMIN_PASSWORD:-local-example-only}"
curl -fsS "$base/health" | grep -q '"ok"'
test "$(curl -s -o /dev/null -w '%{http_code}' "$base/")" = 401
html=$(curl -fsS -u "$creds" "$base/")
grep -q 'data-phx-session' <<<"$html"
for asset in phoenix.min.js phoenix_live_view.min.js connect.js; do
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
curl -fsS "$base/metrics" | grep -q 'kiqside_jobs_total{outcome="ack"}'
echo "Outbox job $id completed"
