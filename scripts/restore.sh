#!/usr/bin/env bash
# Restore to fresh, isolated Docker volumes. Never overwrite a live store.
set -euo pipefail
dir=$(realpath "${1:?Pass the backup directory}")
(cd "$dir" && sha256sum -c SHA256SUMS)
label=ksrestore-$(openssl rand -hex 8)
pg=$label-pg
redis=$label-redis
trap 'docker rm -f "$pg" "$redis" >/dev/null 2>&1 || true' EXIT
export POSTGRES_PASSWORD=${POSTGRES_PASSWORD:?Set the new database password}
docker volume create "$pg"
docker volume create "$redis"
docker run -d --name "$pg" --network none -e POSTGRES_PASSWORD -v "$pg:/var/lib/postgresql/data" postgres:17-alpine >/dev/null
docker run --rm -i --network none -v "$redis:/data" redis:8-alpine sh -ec 'cat > /data/dump.rdb && redis-check-rdb /data/dump.rdb' < "$dir/dump.rdb" >/dev/null
docker run -d --name "$redis" --network none -v "$redis:/data" redis:8-alpine redis-server --appendonly no >/dev/null
for _ in {1..90}; do
  if docker exec "$pg" pg_isready -U postgres -h 127.0.0.1 >/dev/null && [[ $(docker exec "$redis" redis-cli ping) == PONG ]]; then break; fi
  sleep 1
done
docker exec -i "$pg" pg_restore --exit-on-error --single-transaction --no-owner -U postgres -d postgres < "$dir/postgres.dump"
docker exec "$pg" psql -U postgres -Atqc "SELECT count(*) FROM kiqside_outbox"
docker exec "$redis" redis-cli dbsize
docker exec "$redis" redis-cli config set appendonly yes | grep -q OK
for _ in {1..90}; do
  info=$(docker exec "$redis" redis-cli info persistence)
  if grep -q 'aof_rewrite_in_progress:0' <<<"$info" && grep -q 'aof_last_bgrewrite_status:ok' <<<"$info" && grep -q 'aof_enabled:1' <<<"$info"; then
    docker stop "$redis" "$pg" >/dev/null
    echo "Restored to $pg and $redis"
    exit 0
  fi
  sleep 1
done
exit 1
