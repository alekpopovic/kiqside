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
transaction. GET /jobs/{id} reads the result. Both require HTTP Basic auth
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
