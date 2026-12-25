#!/usr/bin/env bash
set -euo pipefail
export MIX_ENV=test WORKERS=${WORKERS:-32} BATCH_SIZE=${BATCH_SIZE:-32}
: "${REDIS_URL:?Specify a disposable Redis instance}"
for jobs in 100000 1000000; do
  REPORT="${TMPDIR:-/tmp}/kiqside-$jobs.json" mix run --no-start bench/load.exs "$jobs"
done
