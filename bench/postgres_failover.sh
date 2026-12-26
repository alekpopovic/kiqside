#!/usr/bin/env bash
# A disposable streaming standby. Fence the old writer before promotion.
set -euo pipefail
net="ks-pg-$(openssl rand -hex 8)"
password=$(openssl rand -hex 18)
image=postgres:17-alpine
docker network create "$net" >/dev/null
cleanup() {
  docker rm -fv "$net-a" "$net-b" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null
}
trap cleanup EXIT
wait_sql() {
  for _ in {1..90}; do
    if [[ $(docker exec "$1" psql -U postgres -Atqc "$2" 2>/dev/null || true) == t ]]; then return; fi
    sleep 1
  done
  echo "Timed out waiting for $1" >&2
  exit 1
}
docker run -d --name "$net-a" --network "$net" --network-alias primary -p 127.0.0.1::5432 \
  -e POSTGRES_PASSWORD="$password" "$image" >/dev/null
wait_sql "$net-a" "select inet_server_port() is null and current_setting('listen_addresses') <> ''"
docker exec -u postgres "$net-a" sh -ec 'echo "host replication postgres samenet scram-sha-256" >> "$PGDATA/pg_hba.conf"; pg_ctl reload'
docker run -d --name "$net-b" --network "$net" -p 127.0.0.1::5432 \
  -e PGPASSWORD="$password" "$image" sh -ec '
  chown postgres "$PGDATA"
  gosu postgres pg_basebackup -D "$PGDATA" -h primary -U postgres -R -X stream
  chmod 700 "$PGDATA"
  exec gosu postgres postgres' >/dev/null
wait_sql "$net-b" 'select pg_is_in_recovery()'
export MIX_ENV=test
KIQ_TEST_PG="postgres://postgres:$password@$(docker port "$net-a" 5432/tcp)/postgres" mix run --no-start bench/crash_job.exs enqueue
target=$(docker exec "$net-a" psql -U postgres -Atqc 'select pg_current_wal_flush_lsn()')
wait_sql "$net-b" "select pg_last_wal_replay_lsn() >= '$target'::pg_lsn"
docker stop "$net-a" >/dev/null
docker exec -u postgres "$net-b" pg_ctl promote
wait_sql "$net-b" 'select not pg_is_in_recovery()'
KIQ_TEST_PG="postgres://postgres:$password@$(docker port "$net-b" 5432/tcp)/postgres" mix run --no-start bench/crash_job.exs recover
