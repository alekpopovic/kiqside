#!/usr/bin/env bash
set -euo pipefail
umask 077
dir=${1:?Pass a new backup directory outside the checkout}
mkdir -m 700 -- "$dir"
docker compose exec -T postgres pg_dump -U postgres -d postgres --format=custom > "$dir/postgres.dump"
docker compose exec -T redis sh -ec '
  file=$(mktemp)
  trap "rm -f $file" EXIT
  redis-cli --rdb "$file" >/dev/null
  redis-check-rdb "$file" >/dev/null
  cat "$file"
' > "$dir/dump.rdb"
(cd "$dir" && sha256sum dump.rdb postgres.dump > SHA256SUMS)
