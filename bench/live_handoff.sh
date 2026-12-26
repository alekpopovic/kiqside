#!/usr/bin/env bash
# Only act on a newly created pair. Both Docker hosts are containers on one machine.
set -euo pipefail
net="kiq-recovery-$(openssl rand -hex 8)"
docker network create "$net" >/dev/null
cleanup_pair() {
  docker rm -fv "$net-primary" "$net-replica" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null
}
trap cleanup_pair EXIT
for role in primary replica; do
  args=()
  if [[ $role == replica ]]; then args=(--replicaof "$net-primary" 6379); fi
  docker run -d --name "$net-$role" --network "$net" -p 127.0.0.1::6379 redis:8-alpine redis-server --save '' --appendonly no --repl-diskless-sync-delay 0 "${args[@]}" >/dev/null
done
wait_key() {
  for _ in {1..120}; do
    if docker exec "$net-replica" redis-cli --raw info replication | tr -d '\r' | grep -qx "$1";then return;fi
    sleep .25
  done
  exit 1
}
wait_key master_link_status:up
export MIX_ENV=test
REDIS_URL="redis://$(docker port "$net-primary" 6379/tcp)" mix run --no-start bench/handoff.exs claim
offset=$(docker exec "$net-primary" redis-cli info replication |tr -d '\r'|sed -n 's/^master_repl_offset://p')
[[ $offset =~ ^[0-9]+$ ]]
for _ in {1..100};do
  applied=$(docker exec "$net-replica" redis-cli info replication |tr -d '\r'|sed -n 's/^slave_repl_offset://p')
  if [[ $applied =~ ^[0-9]+$ ]] && ((applied >= offset));then break;fi
  sleep .1
done
[[ $applied =~ ^[0-9]+$ ]] && ((applied >= offset)) || exit 1
docker kill "$net-primary" >/dev/null
docker exec "$net-replica" redis-cli replicaof no one |grep -qx OK
wait_key role:master
REDIS_URL="redis://$(docker port "$net-replica" 6379/tcp)" mix run --no-start bench/handoff.exs recover
