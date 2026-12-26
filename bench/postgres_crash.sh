#!/usr/bin/env bash
set -euo pipefail
# Always allocate a fresh disposable database. Never use a caller's KIQ_TEST_PG.
db=$(docker run -d -p 127.0.0.1::5432 -e POSTGRES_PASSWORD=isolated postgres:17-alpine)
trap 'docker rm -fv "$db" >/dev/null' EXIT
ready() {
  for _ in {1..60}; do
    if docker exec "$db" pg_isready -h 127.0.0.1 -U postgres >/dev/null; then return; fi
    sleep 1
  done
  exit 1
}
export KIQ_TEST_PG="postgres://postgres:isolated@$(docker port "$db" 5432/tcp)/postgres"
ready
MIX_ENV=test mix run --no-start bench/crash_job.exs enqueue
docker kill "$db" >/dev/null
docker start "$db" >/dev/null
export KIQ_TEST_PG="postgres://postgres:isolated@$(docker port "$db" 5432/tcp)/postgres"
ready
MIX_ENV=test mix run --no-start bench/crash_job.exs recover
