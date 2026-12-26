#!/usr/bin/env bash
set -euo pipefail
: "${REDIS_URL:?Use a disposable database}"
: "${KIQ_TEST_PG:?Use a disposable database}"
export MIX_ENV=test
mix deps.get
if [[ ${1:-} != --host-integration ]]; then
mix hex.audit
mix format --check-formatted
mix compile --warnings-as-errors
mix test --cover
mix credo --strict
mix run --no-start bench/mutations.exs
mix dialyzer
fi
mix run --no-start bench/portable.exs
mix run --no-start bench/pg_recovery.exs
(cd kiqside_web && mix deps.get && mix hex.audit && mix format --check-formatted && mix compile --warnings-as-errors && mix test --no-start && MIX_ENV=prod mix hex.build)
MIX_ENV=dev mix docs --warnings-as-errors
MIX_ENV=dev mix hex.build
if [[ ${1:-} == --integration || ${1:-} == --host-integration ]]; then
  bash bench/cluster.sh
  bash bench/sentinel.sh
  bash bench/replica_lag.sh
  bash bench/live_handoff.sh
  bash bench/pressure.sh
  bash bench/postgres_crash.sh
  bash bench/postgres_failover.sh
  mix run --no-start bench/restart.exs
  mix run --no-start bench/faults.exs
  mix run --no-start examples/postgres.exs
  helm lint deploy/kiqside --set image=example/worker:6
  docker run --rm --entrypoint promtool -v "$PWD/deploy/monitoring:/rules:ro" prom/prometheus:v3.5.0 check config /rules/prometheus.yml
  docker run --rm --entrypoint promtool -v "$PWD/deploy/monitoring:/rules:ro" prom/prometheus:v3.5.0 test rules /rules/rules.test.yml
fi
