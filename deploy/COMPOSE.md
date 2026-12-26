# Compose deployment

Run `docker compose up -d --build --wait` at the repository root. The
`kiqside-local` project builds a host application from this checkout.
It includes the core library, a probe worker, PostgreSQL outbox publisher,
Redis queues, LiveView, Prometheus and Grafana. Data persists in named volumes.
Stop with `docker compose down`. The older `kiqside` project has separate
volumes. Back up and migrate existing data before switching a live system.

| Local URL | Purpose |
|---|---|
| http://localhost:4000 | LiveView dashboard |
| http://localhost:4000/health | Database and queue health |
| http://localhost:4000/metrics | Prometheus exposition |
| http://localhost:9090/targets | Scrape status |
| http://localhost:3000 | Grafana with the Kiqside dashboard |

Both local dashboards use `admin` and `local-example-only` by default.
Set `ADMIN_PASSWORD` and `GRAFANA_PASSWORD` before first boot to override.
Grafana keeps its initial account in its data volume. Change an existing
password through Grafana. Local ports bind only to loopback. If you change
`KIQSIDE_PORT`, set `ALLOWED_ORIGINS` to the browser origin including its port.

Run `bash scripts/compose-smoke.sh` with curl and Python 3 to check access,
assets, an end-to-end job and the Prometheus target through Grafana.
Supply both dashboard passwords if you changed them. POST /jobs enqueues a fixed probe in a database
transaction. GET /jobs/{id} reads the result. Both require HTTP Basic or Bearer authentication
and the `X-Kiqside-Client: api` header. Register your own workers and domain
logic in deploy/host before processing real work. Set `KIQSIDE_STORAGE=postgres`
to use the PostgreSQL job store. Drain first. Changing engines does not move
existing jobs. The host creates tables and indexes at startup, so its database
role needs DDL rights in this example.

## Production configuration

Use a private environment file outside the checkout with mode 0600. Supply
four independent random values for `POSTGRES_PASSWORD` (URL-safe),
`ADMIN_PASSWORD`, `GRAFANA_PASSWORD` and `SECRET_KEY_BASE`.
Generate each with `openssl rand -hex 64`. Set `ALLOWED_ORIGINS` to the
public HTTPS origin. Use a TLS reverse proxy with WebSocket support.
Restrict `/metrics` and `/health` to internal callers. Database and
Prometheus ports are internal. The host and Grafana are bound to loopback.

    docker compose --env-file /secure/kiqside.env -f compose.production.yaml up -d --build --wait

Set `KIQSIDE_IMAGE` and use `--no-build` to use a compatible prebuilt
release. The example is single-host. Arrange backups and test restores.

The authenticated API also provides GET /stats, GET /workflows/{id},
POST /workflows/{id}/signals/{name} and GET /openapi.json. Use the same
client header as for /jobs. The example account has administrative access.
Limit access to trusted operators and replace the sample authorization
callback with your own identity and tenant checks for shared deployments.

## Replicas and optional services

The web and worker services share one image built by the worker service.
Only web publishes the application port. Scale with
`docker compose up -d --scale worker=2 --wait`. Check per-node queue
capacity before adding workers.

For local HTTPS and the additional monitoring services run

    docker compose -f compose.yaml -f compose.observability.yaml -f compose.tls.yaml --profile observability --profile tls up -d --build --wait

Use the same files and profiles for subsequent Compose commands. Either
overlay can be omitted with its profile. Open https://localhost:8443/login
and trust the local Caddy root certificate on the development machine.
Set `KIQSIDE_DOMAIN`, `HTTPS_BIND` and `HTTPS_PORT` for your proxy.
Check the resulting WebSocket origin and certificate before opening access.
Caddy excludes `/health` and `/metrics`. Keep direct service ports private.

Use Grafana Explore to inspect Loki logs and Tempo traces. Log forwarding
is best effort and bounded to 1,000 events per two-second interval. Configure
an Alertmanager receiver before relying on external notifications.

## Accounts

Manage a private JSON file in a protected directory outside the checkout.

    python3 scripts/accounts.py /secure/users.json set alice --role operator --totp
    python3 scripts/accounts.py /secure/users.json list
    export KIQSIDE_USERS="$(cat /secure/users.json)"
    docker compose up -d --no-deps --force-recreate web

Enter the password twice and provide the authenticator's Base32 secret
(at least 20 decoded bytes). Omit `--totp` for a password-only new account.
Use `remove alice` to revoke access. Reload the file and recreate web after
each change. Restarting web invalidates existing eight-hour sessions.

The bootstrap admin uses `ADMIN_PASSWORD` and optional `ADMIN_TOTP`
(unpadded Base32). TOTP accounts cannot use Basic authentication.
Run the Basic-auth smoke check on a disposable stack before enabling admin TOTP.
Set `KIQSIDE_API_KEYS` to a JSON object mapping each key name to a
`role` (viewer or operator) and a random `key` of at least 32 bytes.
Send `Authorization: Bearer <key>` and `X-Kiqside-Client: api` together.

## Backup and recovery

Use the same project, environment and Compose files as the running stack
(for production set `COMPOSE_FILE=compose.production.yaml` and load its secrets).
Stop submissions, drain active jobs, then stop web, worker and all other writers.
Keep Redis and PostgreSQL running. The two snapshots are taken sequentially.

    bash scripts/backup.sh /secure/backup-new
    docker compose start worker web

Protect the backup and copy it off-host. To rehearse recovery, export a fresh
`POSTGRES_PASSWORD` and run `bash scripts/restore.sh /secure/backup-new`.
It checks SHA256SUMS and restores into two new volumes. Inspect the printed
volume names and counts, verify application data and reconcile external effects
before any manual cutover. The live volumes remain attached to the original stack.
