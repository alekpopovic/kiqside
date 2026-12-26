#!/usr/bin/env bash
# Each sample gets a private Redis and no competing Redis clients.
set -euo pipefail
export MIX_ENV=test
out=${1:-tmp/concurrency}
mkdir -p "$out"
db=
cleanup() { if [[ -n "$db" ]]; then docker rm -fv "$db" >/dev/null; fi; }
trap cleanup EXIT
for workers in 50 100 500; do
  db=$(docker run -d -p 127.0.0.1::6379 redis:8-alpine redis-server --save '' --appendonly no)
  for _ in {1..30}; do
    if docker exec "$db" redis-cli ping | grep -qx PONG; then break; fi
    sleep .2
  done
  export REDIS_URL
  REDIS_URL=redis://$(docker port "$db" 6379/tcp)
  WORKERS="$workers" BATCH_SIZE=32 RATE=0 PRELOAD=0 REPORT="$out/$workers.json" mix run --no-start bench/load.exs 15000
  cleanup
  db=
done
