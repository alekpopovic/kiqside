#!/usr/bin/env bash
# Only remove old, private build layers explicitly recognized by build-cache.py.
set -euo pipefail
root=$(docker info --format '{{.DockerRootDir}}')
read -r available total < <(df -B1 --output=avail,size "$root" | tail -1)
if ((available * 10 < total || available < 3221225472)); then
  python3 scripts/build-cache.py --apply
  read -r available total < <(df -B1 --output=avail,size "$root" | tail -1)
  if ((available * 10 < total || available < 3221225472)); then
    echo "Kiqside disk pressure persists. Review make doctor and docker system df." >&2
    if command -v notify-send >/dev/null; then
      notify-send --urgency=critical Kiqside "Low disk space after cache cleanup. Check make doctor." || true
    fi
    exit 1
  fi
fi
printf 'Docker filesystem free: %s bytes\n' "$available"
