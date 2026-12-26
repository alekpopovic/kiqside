#!/usr/bin/env bash
# Run from the checkout root. Test databases and the smoke project are disposable.
set -euo pipefail
project=ksverify$(openssl rand -hex 6)
export COMPOSE_PROJECT_NAME=$project COMPOSE_FILE=compose.production.yaml
redis=
pg=
cleanup_verify() {
  docker compose down -v >/dev/null 2>&1 || true
  if [[ -n "$redis" ]]; then docker rm -f "$redis" >/dev/null; fi
  if [[ -n "$pg" ]]; then docker rm -f "$pg" >/dev/null; fi
}
trap cleanup_verify EXIT
export ADMIN_PASSWORD GRAFANA_PASSWORD POSTGRES_PASSWORD SECRET_KEY_BASE
ADMIN_PASSWORD=$(openssl rand -hex 32)
GRAFANA_PASSWORD=$(openssl rand -hex 32)
POSTGRES_PASSWORD=$(openssl rand -hex 32)
SECRET_KEY_BASE=$(openssl rand -hex 64)
export KIQSIDE_PORT=${VERIFY_PORT:-14000} GRAFANA_PORT=${VERIFY_GRAFANA_PORT:-13000}
export ALLOWED_ORIGINS="http://localhost:$KIQSIDE_PORT" KIQSIDE_STORAGE=postgres
export KIQSIDE_URL=$ALLOWED_ORIGINS
export KIQSIDE_PASSKEY_ORIGIN=$KIQSIDE_URL
unset ADMIN_TOTP KIQSIDE_USERS KIQSIDE_API_KEYS COMPOSE_PROFILES MIX_BUILD_PATH
redis=$(docker run --rm -d -p 127.0.0.1::6379 redis:8-alpine)
pg=$(docker run --rm -d -p 127.0.0.1::5432 -e POSTGRES_PASSWORD postgres:17-alpine)
export REDIS_URL KIQ_TEST_PG MIX_ENV=test
REDIS_URL=redis://$(docker port "$redis" 6379/tcp)
KIQ_TEST_PG=postgres://postgres:$POSTGRES_PASSWORD@$(docker port "$pg" 5432/tcp)/postgres
for _ in {1..60}; do
  if docker exec "$pg" pg_isready -U postgres -h 127.0.0.1 >/dev/null; then break; fi
  sleep 1
done
# The CI matrix already covers core tests, Credo, mutations and Dialyzer.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  bash scripts/check.sh --host-integration
else
  bash scripts/check.sh --integration
fi
(cd deploy/host && export DATABASE_URL="$KIQ_TEST_PG" MIX_ENV=prod && mix deps.get --check-locked && mix format --check-formatted && mix compile --warnings-as-errors && mix run --no-start test/access_test.exs && mix run --no-start test/drafts_test.exs)
bash scripts/phoenix-install.sh
bash scripts/build-release.sh
export KIQSIDE_IMAGE=kiqside-host:$(sed -n 's/^ *version: "\([^"]*\)",$/\1/p' mix.exs)
export KIQSIDE_TENANTS=east,west KIQSIDE_TENANT_QUOTAS='{"east":{"outstanding":100,"concurrency":2}}'
docker compose up --no-build --wait --wait-timeout 120 -d
bash scripts/compose-smoke.sh
bash scripts/restart-stack.sh
# Scope the dashboard only after the API write checks using the unscoped admin.
export KIQSIDE_SCOPES='{"admin":{"tenants":["east","west"]}}'
docker compose up --no-build --no-deps --wait --wait-timeout 120 -d web
(
  cd scripts/browser
  npm ci --ignore-scripts --no-audit
  if [[ -z "${CHROMIUM_PATH:-}" ]]; then npx playwright-core install chromium --only-shell; fi
  node guides.cjs
  npm test
  node roles.cjs
  PREVIEW_HTML=$(mktemp --suffix=.html)
  export PREVIEW_HTML
  trap 'rm -f "$PREVIEW_HTML"' EXIT
  (cd ../../kiqside_web && mix run --no-start ../branding/preview.exs)
  node quality.cjs
  node passkeys.cjs
)
