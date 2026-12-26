#!/usr/bin/env bash
set -euo pipefail
stage=${1:?claim or recover}
dir=${2:?provide a temporary snapshot directory}
test "$stage" = claim || test "$stage" = recover
db=$(docker run -d -p 127.0.0.1::6379 redis:8-alpine redis-server --save '' --appendonly no)
trap 'docker rm -fv "$db" >/dev/null' EXIT
if [[ "$stage" == recover ]]; then
  (cd "$dir" && sha256sum -c SHA256SUMS)
  docker stop "$db" >/dev/null
  docker cp "$dir/dump.rdb" "$db:/data/dump.rdb"
  docker start "$db" >/dev/null
fi
for _ in {1..60};do
  if docker exec "$db" redis-cli ping |grep -qx PONG;then break;fi
  sleep .2
done
export MIX_ENV=test REDIS_URL
REDIS_URL=redis://$(docker port "$db" 6379/tcp)
mix run --no-start bench/handoff.exs "$stage"
if [[ "$stage" == claim ]];then
  mkdir "$dir"
  docker exec "$db" redis-cli SAVE | grep -qx OK
  docker cp "$db:/data/dump.rdb" "$dir/dump.rdb"
  (cd "$dir" && sha256sum dump.rdb > SHA256SUMS)
fi
