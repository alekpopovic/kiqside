#!/usr/bin/env bash
# Never change memory limits, persistence or files on a caller-supplied database.
set -euo pipefail
prefix=ks-pressure-$(openssl rand -hex 8)
cleanup_pressure() {
  docker rm -fv "$prefix-a" "$prefix-b" >/dev/null 2>&1 || true
}
trap cleanup_pressure EXIT
ready() {
  for _ in {1..80}; do
    if [[ $(docker exec "$1" redis-cli ping 2>/dev/null) == PONG ]]; then return; fi
    sleep .15
  done
  return 1
}
for node in "$prefix-a" "$prefix-b"; do
  docker run -d --name "$node" --tmpfs /data:size=4m,mode=1777 -p 127.0.0.1::6379 \
    redis:8-alpine redis-server --save 3600 1000 --maxmemory-policy noeviction >/dev/null
  ready "$node"
done
export REDIS_URL
REDIS_URL=redis://$(docker port "$prefix-a" 6379/tcp)
MIX_ENV=test mix run --no-start -e '
Application.put_env(:kiqside,:storage_only,true)
{:ok,_} = Application.ensure_all_started(:kiqside)
defmodule PressureJob do
  use Kiqside.Worker
  def perform([]),do: :ok
end
alias Kiqside.Storage.Adapter
{:ok,_} = PressureJob.enqueue([])
{:ok,"OK"} = Adapter.command(~w(CONFIG SET maxmemory 1))
{:error,_} = PressureJob.enqueue([])
{:ok,"OK"} = Adapter.command(~w(CONFIG SET maxmemory 0))
{:ok,_} = PressureJob.enqueue([])
{:ok,%{queues: queues}} = Kiqside.stats()
2 = Enum.sum(Enum.map(queues,& &1.size))
'
# Force an RDB failure on a bounded tmpfs, then verify recovery.
docker exec "$prefix-a" sh -c 'test "$(stat -f -c %T /data)" = tmpfs && dd if=/dev/zero of=/data/pad bs=4096 count=1024' >/dev/null
redis_pressure() { docker exec "$prefix-a" redis-cli --raw "$@"; }
[[ $(redis_pressure SAVE) == ERR* ]]
redis_pressure BGSAVE >/dev/null
for _ in {1..60}; do
  if redis_pressure INFO persistence | grep -q rdb_last_bgsave_status:err; then break; fi
  sleep .1
done
[[ $(redis_pressure SET blocked 1) == MISCONF* ]]
docker exec "$prefix-a" rm /data/pad
[[ $(redis_pressure SAVE) == OK ]]
[[ $(redis_pressure SET recovered 1) == OK ]]
# A simultaneous outage must be visible on both endpoints.
docker pause "$prefix-a" "$prefix-b" >/dev/null
for node in "$prefix-a" "$prefix-b"; do
  port=$(docker port "$node" 6379/tcp)
  if timeout 1 redis-cli -h 127.0.0.1 -p "${port##*:}" ping 2>/dev/null | grep -q PONG; then exit 1; fi
done
docker unpause "$prefix-a" "$prefix-b" >/dev/null
ready "$prefix-a"
ready "$prefix-b"
[[ $(redis_pressure GET recovered) == 1 ]]
echo 'Verified admission under OOM, full tmpfs recovery and simultaneous endpoint stalls'
