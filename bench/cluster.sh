(
set -e
dir=$(mktemp -d)
cleanup_cluster(){ for pid in $(cat "$dir"/*/pid 2>/dev/null); do kill "$pid" || true; done; }
trap cleanup_cluster EXIT
for p in 17400 17401 17402; do
 mkdir "$dir/$p"
 redis-server --bind 127.0.0.1 --port "$p" --dir "$dir/$p" --daemonize yes --pidfile "$dir/$p/pid" --cluster-enabled yes --save "" --logfile "$dir/$p/log"
done
sleep 1
redis-cli --cluster create 127.0.0.1:17400 127.0.0.1:17401 127.0.0.1:17402 --cluster-yes >"$dir/create.log"
sleep 2
KIQ_CLUSTER_URLS=redis://127.0.0.1:17400,redis://127.0.0.1:17401,redis://127.0.0.1:17402 mix run --no-start bench/cluster.exs
)
