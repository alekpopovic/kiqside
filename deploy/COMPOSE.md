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

## Version 7 operations

The host stores dashboard accounts, browser sessions, API key digests and
request counts in PostgreSQL. Keep the same database when updating web.
Environment-defined names remain reserved. An administrator can add a
viewer or operator, rotate a managed password or API key, and revoke browser
sessions on the Users page. Use the administration page over HTTPS.
A login with an environment account must be repeated after web restarts.

Set `KIQSIDE_BATCH_SIZE` from 1 through 100 to opt into adaptive batches.
Set `KIQSIDE_MAX_PROCESSORS` between `KIQSIDE_CONCURRENCY` and 100 to
enable adaptive default queue sizing. A manual capacity override wins.
Keep an eye on total concurrency across worker replicas. Prometheus discovers
worker addresses by DNS. Select a tenant in Grafana when monitoring a
multi-tenant host. Shared queue gauges represent the same store on each
replica. Avoid summing these gauges across replicas.

For Kubernetes, install a resource metrics provider, set CPU requests
and enable `autoscaling.enabled` in the Helm chart. Adjust
`autoscaling.minReplicas`, `autoscaling.maxReplicas` and
`autoscaling.cpuPercent`. The default chart uses fixed replica counts.

For outbound alerts copy `deploy/monitoring/receivers.example.yml` outside
the checkout, set real Slack, Discord and SMTP credentials, limit access to
the file and set `ALERTMANAGER_CONFIG` to its absolute path. Start the
observability profile and check delivery with a test alert. No destinations
are enabled by default.

## Optional single sign-on

Register a confidential OAuth client with an OpenID Connect provider.
Use the exact HTTPS callback URL ending in `/auth/oidc/callback` and set
`OIDC_ISSUER`, `OIDC_REDIRECT_URI`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`
and `OIDC_SUBJECTS` on web. The final value is a JSON map of provider
subject IDs to viewer, operator or admin roles. An example is
`{"subject-123":"viewer"}`. Require MFA at the provider. Reserve
the `oidc:` namespace for provider identities. Only mapped subjects
can open a session. Recreate web after changes.

## Scheduled restore rehearsals

Run `bash scripts/backup-check.sh /secure/snapshots` for independent online
snapshots and a temporary restore. Only verified backups have a `verified`
marker. Stop writers first when both snapshots must reflect the same instant.
Set an external retention policy and watch disk space. The script keeps
snapshots and removes the two volumes from each successful rehearsal.

For a checkout at `~/kiqside` copy both `deploy/systemd/kiqside-backup.*`
units to `~/.config/systemd/user/` and set your Compose project and secret
environment in `~/.config/kiqside/backup.env` with mode 0600. Use
`systemctl --user daemon-reload` and `systemctl --user enable --now kiqside-backup.timer`.
The user service needs Docker access and an active user manager.

## Development and testing

Run `mix deps.get` in the checkout. Use
`docker compose -f compose.yaml -f compose.maintenance.yaml --profile dev run --rm dev`
for an interactive Elixir shell or replace both occurrences of `dev` with
`test` to run tests against isolated Redis and PostgreSQL services.
The test stores use tmpfs. Use a separate Compose project name for tests.
`bash scripts/verify.sh` also stops and restarts its disposable stack
while a committed outbox job awaits publication.

## Optional infrastructure metrics

Use the monitoring overlay on a trusted Linux Docker host. Node Exporter and cAdvisor receive read-only host mounts. Check the mount paths before enabling them. The stack does not mount the Docker API socket. Some container names and per-container metrics can be unavailable on restricted hosts. Production installations should set EXPORTER_DATABASE_URL to a dedicated monitoring account with pg_monitor access. The default URL targets the local demo only.

```sh
docker compose -f compose.yaml -f compose.monitoring.yaml --profile monitoring up -d
docker compose -f compose.yaml -f compose.observability.yaml --profile observability up -d
```

Combine both overlay files and both profile flags in a single command to run everything. The observability overlay sends OTLP traces through a batching collector to Tempo and forwards execution events to Loki. Configure Alertmanager destinations before relying on notifications. The default six services use rotating logs. Set PROM_RETENTION_TIME, PROM_RETENTION_SIZE and KIQSIDE_DEAD_LIMIT to adjust storage budgets.

Run `python3 scripts/build-cache.py` to inspect redundant Kiqside builder layers. Add `--apply` to remove the verified subset while keeping the newest two builds.

## Dashboard scopes

Set KIQSIDE_TENANTS on the worker and web services to a comma-separated list of additional namespaces. KIQSIDE_SCOPES is a JSON object keyed by dashboard actor. This example lets an operator pause or resume the default queue in the default namespace and the east tenant.

```json
{"operator1":{"tenants":["east"],"queues":["default"],"actions":["pause","resume"]}}
```

All users retain the default namespace view. A queues list limits mutations and leaves read access to the selected tenant intact. Scope rules only narrow role permissions. Scoped actors cannot write through the host API. Tenant controls never grant account or outbox administration.

The supplied user timer stores snapshots in `~/.local/share/kiqside/daily` by default. It retains seven verified snapshots and skips a new run with an error below 3 GiB free. Keep a separate encrypted off-host copy for disaster recovery.

For persistent MFA in the local stack, run `bash scripts/local-mfa.sh` once before `docker compose up -d --wait`. The optional ignored file `.kiqside.local.env` holds the web encryption key. Keep a private copy with your backup keys. Production continues to require an externally provided SECRET_KEY_BASE.

### Session and network controls

Set `KIQSIDE_SESSION_SECONDS` to 300–86400 seconds for new password and OIDC sessions. The default is eight hours. `KIQSIDE_ALLOWED_IPS` accepts comma-separated IPv4 and IPv6 addresses or CIDR networks. Leave it empty to allow all peers. Only /health bypasses the list. Include monitoring peers and enforce client restrictions on a trusted reverse proxy because the application sees the direct connection and ignores forwarded headers.

Password login locks after KIQSIDE_LOGIN_ATTEMPTS failures (default 10) within a five-minute window. For a managed account, store up to ten comma-separated values from the output of `openssl rand -hex 16` in a password manager and enter it in the optional recovery field during MFA enrollment. Sign in with the normal password and that single-use code if the authenticator is unavailable. Enrolling again replaces the code. Leaving the field empty clears it. Static administrator credentials are managed through the environment.

### Failover drills

Build the local worker image, then run `bash scripts/sentinel-drill.sh`. The script creates a temporary Compose project with three Sentinel processes and a replica, checks replication, stops the primary, waits for both roles to reconnect and removes only its temporary volumes. Use the overlay exclusively through this drill. Its static initial topology is unsuitable for restarting an old primary after promotion. For an existing Sentinel service, set `KIQSIDE_SENTINELS` to comma-separated Redis URLs and `KIQSIDE_SENTINEL_GROUP` to its monitored group.

Run `bash bench/postgres_failover.sh` with Docker and the test dependencies installed. It checks WAL replay before stopping the writer, promotes the standby and reconnects with the new URL to recover a reserved job. These single-host drills do not measure network partitions or cross-zone failover.

The Helm worker Deployment waits five seconds after readiness and permits one surge pod with zero unavailable during updates. Set `hostSecret` for the bundled worker and its health probe. The disruption budget allows one voluntary eviction. Keep at least two replicas and enough spare capacity for the surge.

### Make commands

Run `make help` for local tasks. `make doctor` checks the resolved Compose ports, available disk space and age of the last verified local backup. `make dev` starts the local stack. `make stop` preserves volumes. `make ha` runs two isolated failover drills. `make restore SNAPSHOT=/absolute/path` expects a fresh POSTGRES_PASSWORD in the environment and restores to new volumes only.

For a new production project, run `make init` once. Back up the resulting private file before deploying. Existing credentials are never replaced.

```sh
docker compose --env-file "${XDG_CONFIG_HOME:-$HOME/.config}/kiqside/production.env" -f compose.production.yaml up -d --build --wait
```

### Backlog scaling and service levels

The Prometheus rules compute queue wait percentiles, the fraction of jobs starting within one second and sustained backlog growth. The bundled 99% target is configurable in the rule file. Keep only the notification channels in use in the external Alertmanager configuration. The example includes SMTP, Slack, Discord and a Teams workflow.

To combine CPU and queue depth, expose the recorded `kiqside_queue_depth` through a Kubernetes external metrics adapter scoped to the application namespace. Keep separate namespaces for unrelated installations. Map the queue and tenant labels, using an empty tenant for the default. Verify the external metric before enabling `autoscaling.enabled=true` and `queueScaling.enabled=true`. Set `queueScaling.queue` and `queueScaling.jobsPerReplica`. The chart targets one replica per 100 pending jobs by default and retains the configured replica bounds.

## Managed passkeys

Set KIQSIDE_PASSKEY_ORIGIN to the exact external HTTPS origin (or http://localhost:4000 for local testing), without a path or trailing slash. Use a dedicated host. At /login, enter a managed account's credentials including any configured second factor and choose Register passkey. Enrollment replaces the previous credential. Sign in with a discoverable ES256 credential and device verification. Static and OIDC users continue to use their existing sign-in methods. Resetting the managed password, re-enrolling MFA or deleting the account invalidates its passkey. The original password and MFA path remains available. Leave the origin unset to disable passkeys.

## Scheduled key rotation

Provision a dedicated managed key with a 30-day lifetime in Users. Run `bash scripts/rotate-key.sh NAME` to replace it once. The old token stops working immediately. Consumers must reopen the private file at `~/.config/kiqside/keys/NAME` after replacement and retry a request that overlaps rotation. If interrupted, rerun the command to finish publishing the pending token.

For opt-in weekly rotation, copy the two kiqside-rotate@ units from deploy/systemd to ~/.config/systemd/user, check the working directory and Compose environment, run `systemctl --user daemon-reload` and enable `systemctl --user enable --now kiqside-rotate@NAME.timer`. The script preserves the existing role and refuses to revive an expired or revoked key. The default checkout is ~/kiqside. Only configure the timer for consumers that can reload the credential.

## Disk maintenance

The optional kiqside-disk user timer checks the Docker filesystem hourly. Below 10% free space or 3 GiB it calls scripts/build-cache.py to remove unused private build records for older Kiqside releases, keeping the two newest builds. Images, volumes and backups are excluded. Persistent pressure fails the service and triggers a desktop warning when available. Check `journalctl --user -u kiqside-disk`. Adjust WorkingDirectory if the checkout is outside ~/kiqside.

## Tenant quotas

Configure the same tenant names and limits on every web and worker node. For example, add the following to the Compose environment file.

```dotenv
KIQSIDE_TENANTS=east,west
KIQSIDE_TENANT_QUOTAS='{"east":{"outstanding":100,"concurrency":2},"west":{"concurrency":4}}'
KIQSIDE_SCOPES='{"admin":{"tenants":["east","west"]}}'
```

Use positive integers. Omit a limit to leave that dimension unrestricted by tenant quota. Outstanding jobs include active, delayed and dependency-blocked work. Concurrency counts active leases. Select a tenant on Overview or Queues to inspect usage. Configure tenant access separately with KIQSIDE_SCOPES. In Helm, set the tenants list and the tenantQuotas map to the same values.

## Verify telemetry

Build the host image and run `KIQSIDE_IMAGE=kiqside-host:local bash scripts/check-observability.sh` from the repository root. Reserve loopback ports 14875 and 13875 or set `VERIFY_PORT` and `VERIFY_GRAFANA_PORT`. The disposable project submits a job, queries Loki and Tempo through Grafana, then removes its own volumes.
