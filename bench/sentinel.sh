#!/usr/bin/env bash
set -euo pipefail
dir=$(mktemp -d)
cleanup_sentinel() {
  for file in "$dir"/*.pid; do
    if [[ -f "$file" ]]; then kill "$(cat "$file")" || true; fi
  done
}
trap cleanup_sentinel EXIT
for port in 17500 17501; do
  if redis-cli -p "$port" ping >/dev/null 2>&1; then exit 1; fi
done
redis-server --port 17500 --bind 127.0.0.1 --save '' --dir "$dir" \
  --pidfile "$dir/primary.pid" --daemonize yes
cat >"$dir/sentinel.conf" <<CONFIG
bind 127.0.0.1
port 17501
dir $dir
daemonize yes
pidfile $dir/sentinel.pid
sentinel monitor jobs 127.0.0.1 17500 1
CONFIG
redis-server "$dir/sentinel.conf" --sentinel
sleep 1
mix run --no-start -e '
Application.put_env(:kiqside,:sentinel,group: "jobs",sentinels: ["redis://127.0.0.1:17501"])
{:ok,_}=Application.ensure_all_started(:kiqside)
{:ok,_}=Kiqside.health()
{:ok,1}=Kiqside.pause(:default)
{:ok,1}=Kiqside.resume(:default)
IO.puts("Sentinel discovery and writes passed")
'
