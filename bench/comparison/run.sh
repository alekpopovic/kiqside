#!/usr/bin/env bash
# Only run against the two disposable services created below.
set -euo pipefail
name="comparison-$(openssl rand -hex 6)"
pass=$(openssl rand -hex 18)
trap 'docker rm -fv "$name-r" "$name-p" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name-p" -p 127.0.0.1::5432 -e POSTGRES_PASSWORD="$pass" postgres:17-alpine >/dev/null
docker run -d --name "$name-r" -p 127.0.0.1::6379 redis:8-alpine >/dev/null
export BENCH_PG="postgres://postgres:$pass@$(docker port "$name-p" 5432/tcp)/postgres"
export REDIS_URL="redis://$(docker port "$name-r" 6379/tcp)"
export ERL_FLAGS="+S 3:3" MIX_ENV=test WORKERS=32 BATCH_SIZE=32 RATE=0
tmp=$(mktemp)
REPORT="$tmp" mix run --no-start bench/load.exs 5000
cat "$tmp"; echo; unlink "$tmp"
timeout 120 sidekiq _7.3.10_ -r ./bench/comparison/sidekiq.rb -c 32
timeout 240 elixir bench/comparison/oban.exs
