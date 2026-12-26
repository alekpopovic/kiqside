#!/usr/bin/env bash
set -euo pipefail
: "${KIQSIDE_IMAGE:?Set the release image}"
root=$(cd "$(dirname "$0")/.." && pwd)
helm template kiqside "$root/deploy/kiqside" --set-string image="$KIQSIDE_IMAGE" --set-string hostSecret="${KIQSIDE_HOST_SECRET:-kiqside-host}" "$@"
