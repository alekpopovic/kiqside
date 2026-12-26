#!/usr/bin/env bash
# Exercise only the disposable stack created by verify.sh.
set -euo pipefail
[[ ${COMPOSE_PROJECT_NAME:-} =~ ^ksverify[0-9a-f]{12}$ && ${COMPOSE_FILE:-} == compose.production.yaml ]]
url="http://127.0.0.1:${KIQSIDE_PORT:?}"
probe_request(){
  curl -fsS -u "admin:${ADMIN_PASSWORD:?}" -H "X-Kiqside-Client: api" "$@"
}
# Leave a committed outbox record pending while all services restart.
docker compose stop worker
payload=$(probe_request -X POST "$url/jobs")
id=$(python3 -c 'import sys,json; print(json.loads(sys.argv[1])["id"])' "$payload")
docker compose stop
docker compose up -d --no-build --wait --wait-timeout 180
for _ in {1..60}; do
  result=$(probe_request "$url/jobs/$id" 2>/dev/null) || { sleep 1; continue; }
  if python3 -c 'import sys,json; sys.exit(json.loads(sys.argv[1])["probe"]!=json.loads(sys.argv[2]).get("probe"))' "$payload" "$result";then
    echo "Recovered the pending outbox job after full Compose restart"
    exit 0
  fi
  sleep 1
done
exit 1
