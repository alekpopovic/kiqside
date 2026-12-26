#!/usr/bin/env bash
set -euo pipefail
: "${REDIS_URL:?Use a disposable Redis}"
export MIX_ENV=test
base=$(git rev-parse --verify "${1:-HEAD^}^{commit}")
count=${2:-10000}
out=${REPORT_DIR:-$PWD/tmp/benchmark}
mkdir -p "$out"
out=$(cd "$out" && pwd)
previous=$(mktemp -d)
trap 'rm -rf "$previous"' EXIT
git archive "$base" | tar -x -C "$previous"
cp -R deps "$previous/deps"
(cd "$previous" && mix compile && REPORT="$out/baseline.json" mix run --no-start bench/load.exs "$count")
BASELINE="$out/baseline.json" REPORT="$out/sample.json" mix run --no-start bench/load.exs "$count"
