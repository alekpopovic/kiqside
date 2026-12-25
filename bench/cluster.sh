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
    --pidfile "$dir/$p/pid" --cluster-enabled yes --save "" --logfile "$dir/$p/log"
done
sleep 1
redis-cli --cluster create "${hosts[@]}" --cluster-replicas 1 --cluster-yes >"$dir/create.log"
for _ in {1..60}; do
  if redis-cli -p 17403 info replication | grep -q master_link_status:up; then break; fi
  sleep 0.5
done
export KIQ_CLUSTER_URLS
KIQ_CLUSTER_URLS=$(IFS=,; echo "${hosts[*]/#/redis://}")
KIQ_SWITCH=1 mix run --no-start bench/cluster.exs
