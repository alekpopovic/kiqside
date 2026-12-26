#!/usr/bin/env bash
# Use a private ephemeral Redis and do not inherit a live connection.
set -euo pipefail
case ${1:-} in
  week) export JOBS=0 WINDOW=100 SECONDS_TO_RUN=604800 ;;
  stress) export JOBS=100000000 WINDOW=10000 ;;
  soak) export JOBS=0 WINDOW=100 SECONDS_TO_RUN=259200 ;;
  volume) export JOBS=10000000 WINDOW=10000 ;;
  smoke) export JOBS=1000 WINDOW=250 ;;
  *) echo 'Usage: bash scripts/endurance.sh soak|volume|week|stress|smoke' >&2; exit 2 ;;
esac
export MIX_ENV=test
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
dir=$(mktemp -d)
redis-server --bind 127.0.0.1 --port "$port" --dir "$dir" --save '' --appendonly no >"$dir/server.log" 2>&1 &
server=$!
cleanup() {
  kill "$server" 2>/dev/null || true
  wait "$server" || true
  unlink "$dir/server.log"
  rmdir "$dir"
}
trap cleanup EXIT
for _ in {1..30}; do
  if [[ "$(redis-cli -p "$port" config get dir 2>/dev/null|tail -1)" == "$dir" ]]; then break; fi
  sleep 0.1
done
test "$(redis-cli -p "$port" config get dir|tail -1)" = "$dir"
export REDIS_URL=redis://127.0.0.1:$port
echo "Revision $(git rev-parse HEAD) · $1"
mix run --no-start bench/endurance.exs
