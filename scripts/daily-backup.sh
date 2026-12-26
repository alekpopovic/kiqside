#!/usr/bin/env bash
# Only expire verified snapshots created by this timer in its private directory.
set -euo pipefail
umask 077
base="${XDG_DATA_HOME:-$HOME/.local/share}/kiqside/daily"
mkdir -p "$base"
exec 8>"$base/.daily.lock"
flock -n 8
free=$(df --output=avail -k "$base" | tail -1)
last=$(du -sk "$base"/[0-9]* 2>/dev/null | sort -nr | head -1 | cut -f1 || true)
reserve=$((3145728 + 3 * ${last:-0}))
if (( free < reserve )); then
  echo 'Daily backup paused below reserve for a snapshot and restore' >&2
  exit 1
fi
report=$(bash scripts/backup-check.sh "$base")
echo "$report"
if [[ -n ${KIQSIDE_BACKUP_URI:-} ]]; then
  bash scripts/backup-upload.sh "${report##*Verified }"
fi
python3 - "$base" <<'PY'
from pathlib import Path
import re
import sys
base = Path(sys.argv[1])
files = {"postgres.dump","dump.rdb","SHA256SUMS","restore.log","verified"}
def complete(path):
    return (not path.is_symlink() and path.is_dir() and re.fullmatch(r"\d{8}T\d{6}Z",path.name)
            and {p.name for p in path.iterdir()} == files
            and all(p.is_file() and not p.is_symlink() for p in path.iterdir()))
for path in sorted(p for p in base.iterdir() if complete(p))[:-7]:
    for name in files:
        (path/name).unlink()
    path.rmdir()
PY
