#!/usr/bin/env bash
# Online snapshots are independent. Stop writers before a coordinated snapshot.
set -euo pipefail
umask 077
root=$(realpath -m "${1:?Provide an external backup directory}")
case "$root/" in "$PWD/"*) echo "Choose a directory outside the checkout" >&2; exit 2;; esac
mkdir -p "$root"
exec 9>"$root/.check.lock"
flock -n 9
dir="$root/$(date -u +%Y%m%dT%H%M%SZ)"
bash scripts/backup.sh "$dir"
log="$dir/restore.log"
POSTGRES_PASSWORD=$(openssl rand -hex 32) bash scripts/restore.sh "$dir" >"$log"
read -r _ _ pg _ redis < <(tail -1 "$log")
[[ "$pg" =~ ^ksrestore-[a-f0-9]{16}-pg$ && "$redis" == "${pg%-pg}-redis" ]]
docker volume rm "$pg" "$redis" >/dev/null
touch "$dir/verified"
echo "Verified $dir"
