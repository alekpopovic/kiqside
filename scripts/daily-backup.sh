#!/usr/bin/env bash
# Only expire verified snapshots created by this timer in its private directory.
set -euo pipefail
umask 077
base="${XDG_DATA_HOME:-$HOME/.local/share}/kiqside/daily"
mkdir -p "$base"
exec 8>"$base/.daily.lock"
flock -n 8
free=$(df --output=avail -k "$base" | tail -1)
if (( free < 3145728 )); then
  echo 'Daily backup paused below 3 GiB available' >&2
  exit 1
fi
bash scripts/backup-check.sh "$base"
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
