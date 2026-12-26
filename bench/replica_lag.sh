#!/usr/bin/env bash
# Exercise replication lag and a network partition only on disposable instances.
set -euo pipefail
network=kiqside-lag-$(openssl rand -hex 6)
leader=$network-primary
replica=$network-replica
docker network create --internal "$network" >/dev/null
cleanup_lag() {
  docker unpause "$replica" >/dev/null 2>&1 || true
  docker rm -f "$leader" "$replica" >/dev/null 2>&1 || true
  docker network rm "$network" >/dev/null
}
trap cleanup_lag EXIT
docker run --rm -d --name "$leader" --network "$network" redis:8-alpine redis-server --repl-diskless-sync-delay 0 --protected-mode no >/dev/null
docker run --rm -d --name "$replica" --network "$network" redis:8-alpine redis-server --replicaof "$leader" 6379 --protected-mode no >/dev/null
wait_for_replica() {
  for _ in {1..90}; do
    if [[ $(docker exec "$replica" redis-cli --raw llen jobs 2>/dev/null) == "$1" ]]; then return; fi
    sleep 1
  done
  echo "Replication failed at $1" >&2
  exit 1
}
docker exec "$leader" redis-cli rpush jobs before >/dev/null
wait_for_replica 1
docker pause "$replica" >/dev/null
docker exec "$leader" redis-cli rpush jobs delayed >/dev/null
docker unpause "$replica" >/dev/null
wait_for_replica 2
docker network disconnect "$network" "$replica"
docker exec "$leader" redis-cli rpush jobs isolated >/dev/null
sleep "${PARTITION_SECONDS:-5}"
test "$(docker exec "$replica" redis-cli --raw llen jobs)" = 2
docker network connect "$network" "$replica"
wait_for_replica 3
test "$(docker exec "$replica" redis-cli --raw lrange jobs 0 -1)" = "$(printf 'before\ndelayed\nisolated')"
echo "Replica recovered all writes in order after a pause and network partition"
