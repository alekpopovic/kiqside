#!/usr/bin/env bash
set -euo pipefail
dir=$(mktemp -d)
cleanup_cluster() {
  for file in "$dir"/*/pid; do
    if [[ -f "$file" ]]; then kill "$(cat "$file")" || true; fi
  done
}
trap cleanup_cluster EXIT
hosts=()
for p in {17400..17405}; do
  if redis-cli -p "$p" ping >/dev/null 2>&1; then exit 1; fi
  mkdir "$dir/$p"
  hosts+=("127.0.0.1:$p")
  redis-server --bind 127.0.0.1 --port "$p" --dir "$dir/$p" --daemonize yes \
    --pidfile "$dir/$p/pid" --cluster-enabled yes --cluster-node-timeout 2000 --save "" --logfile "$dir/$p/log"
done
sleep 1
redis-cli --cluster create "${hosts[@]}" --cluster-replicas 1 --cluster-yes >"$dir/create.log"
for _ in {1..60}; do
  if redis-cli -p 17403 info replication | grep -q master_link_status:up; then break; fi
  sleep 0.5
done
export KIQ_CLUSTER_URLS
KIQ_CLUSTER_URLS=$(IFS=,; echo "${hosts[*]/#/redis://}")
mix run --no-start examples/cluster.exs
KIQ_SWITCH=1 mix run --no-start bench/cluster.exs
# Stop an isolated primary after its replica has copied a probe value.
master=$(redis-cli -p 17405 info replication | tr -d '\r' | sed -n 's/^master_port://p')
if [[ "$master" == "" ]]; then
  replica=17404
  master=$(redis-cli -p "$replica" info replication | tr -d '\r' | sed -n 's/^master_port://p')
else
  replica=17405
fi
[[ -f "$dir/$master/pid" ]]
for n in {1..200}; do
  key="ks-probe-$n"
  if [[ $(redis-cli -p "$master" SET "$key" synced) == OK ]]; then break; fi
done
for _ in {1..100}; do
  if printf 'READONLY\nGET %s\n' "$key" | redis-cli -p "$replica" --raw | grep -q synced; then break; fi
  sleep .1
done
printf 'READONLY\nGET %s\n' "$key" | redis-cli -p "$replica" --raw | grep -q synced
kill -KILL "$(cat "$dir/$master/pid")"
rm "$dir/$master/pid"
for _ in {1..150}; do
  if [[ $(redis-cli -p "$replica" GET "$key") == synced ]]; then break; fi
  sleep .1
done
[[ $(redis-cli -p "$replica" GET "$key") == synced ]]
echo "Abrupt isolated primary loss recovered replicated state"
KIQ_CLUSTER_URLS=$(echo "$KIQ_CLUSTER_URLS" | tr "," "\n" | grep -v ":$master$" | paste -sd "," -)
mix run --no-start bench/cluster.exs
