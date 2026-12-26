# Kiqside operations guide

See [Upgrading to version 8](UPGRADING.md) for older stores and workflow recovery.

## Upgrading from version 3

1. Rehearse against a restored backup. Keep the namespace, tenants, queue names,
   worker modules, encryption keys and fence counters unchanged. Stop producers,
   cron submissions and outbox publishers. Drain active leases and stop all old
   consumers before importing. Keep new consumers offline until verification.
2. For Redis, v2 and v3 pending references remain readable. Versionless job
   envelopes are accepted. For v1, perform the reference migration below.
   For ETS, finish all work before shutdown. Its data lives in memory.
3. For PostgreSQL, add `ecto_sql` and `postgrex` in the host project. Set
   `storage: Kiqside.Storage.Postgres, repo: MyApp.Repo`. Run `mix kiqside.migrate`
   in the host with the maintenance configuration. For each configured tenant
   repeat with `KIQSIDE_TENANT=east mix kiqside.migrate`, substituting its name.
   The command creates the schema and imports a legacy `kiqside_state` row in
   one transaction per namespace. It requires schema privileges. A fresh store
   reports `:initialized`. Expect `:imported` for every old snapshot. A repeated
   run returns `:already_imported`. The source is retained. Active leases or
   existing destination rows block the copy. Investigate them before retrying.
   Sequence values may advance even if a transaction rolls back.
4. For a fresh PostgreSQL deployment, `mix kiqside.gen.migration` generates an
   Ecto migration for the store and outbox. Neither this DDL nor the optional
   `auto_migrate: true` startup setting imports old snapshots. Upgrade existing
   outbox tables with `Kiqside.Outbox.upgrade(MyApp.Repo)`.
5. Use `mix kiqside.stats`, `mix kiqside.dead`, representative pending IDs and
   results to compare each namespace with the backup. Check paused queues and
   dependency ordering. Start a canary worker, then restore normal traffic.
   Before new writes, rollback can use the stopped v3 store. After new writes,
   reconcile completed effects, leases and new jobs before restoring a backup.


## Upgrading from version 2

Stop producers, drain active jobs and stop older workers before switching versions. Back up Redis and PostgreSQL. Version 3 workers maintain dependency sets and lease fences that older workers cannot update. Keep the same namespace and retain the fence counter. Run `Kiqside.Outbox.upgrade(MyApp.Repo)` before using the new outbox code. Start with compression and encryption disabled for legacy data. Do not mix encoded formats across worker versions.

## Upgrading from version 1

Version 2 stores pending payloads in the `jobs` hash. Queue lists and the schedule
sorted set contain `@<id>` references. Active reservations and dead letters retain
the original JSON. Version 1 consumers cannot read the new references.

1. Stop all producers, schedulers and consumers. Drain outstanding work where
   possible. Back up Redis and verify restoration in a separate database.
2. Keep the existing namespace and queue names. Configure
   `config :kiqside, storage_only: true` on a single maintenance instance.
   This starts the transport without schedulers or workers.
3. Run `Kiqside.Migration.run()` once for each namespace. For tenant queues,
   use `Kiqside.Tenant.run("east", &Kiqside.Migration.run/0)`. Inspect each
   returned queue and processed count. Entries are processed in pages of 100.
   Existing references are skipped. Running the command twice is safe while
   traffic is stopped. Invalid JSON is left for dead-letter handling.
4. Verify representative IDs with `Kiqside.pending(id)`. Remove
   `storage_only`, start the new workers, then resume producers.
   To roll back before live writes resume, restore the backup. After traffic
   resumes reconcile new work before restoring an older snapshot.

Moving from standalone Redis to Cluster also changes key prefixes. Use a fresh
namespace or move data separately. The migration command only converts payloads
in the current database and namespace.

## Queue limits and nodes

```elixir
config :kiqside,
  queues: [
    default: 4,
    emails: [concurrency: 10, global_limit: 25, rate_limit: {100, :minute}]
  ],
  result_ttl: 86_400,
  dead_limit: 10_000,
  history_limit: 1_000,
  pool_size: 4,
  connect_timeout: 5_000,
  command_timeout: 5_000,
  backoff_initial: 250,
  backoff_max: 10_000,
  breaker_threshold: 5,
  breaker_reset: 2_000
```

All nodes must agree on queue names, limits and worker definitions. Each named
queue gets its own processors per node. `Kiqside.scale(:emails, 3)` changes the
local count until restart. Zero drains the local queue's processors. Use
`Kiqside.pause/1` for a shared pause. Rate windows start on the first reservation.
An integer window is milliseconds. A bare rate is per second. Limits are per
tenant. Recovery releases global slots held by abandoned reservations.

Use `Kiqside.health()` for readiness and `Kiqside.Nodes.list()` for heartbeats.
Membership expires after 15 seconds. `Kiqside.History.list(100)` returns bounded
outcome metadata. `Kiqside.Metrics.prometheus()` produces text for a protected
endpoint. Monitor `[:kiqside, :redis, :command]` for duration and status.
The built-in Redis adapter opens a circuit per connection after consecutive
transport failures. Timeouts may mean the server already committed a write.

## Middleware and retries

```elixir
defmodule MyApp.Logging do
  @behaviour Kiqside.Middleware
  require Logger

  def call(job, next) do
    Logger.info("Processing job #{job.id}")
    next.(job)
  end
end

defmodule MyApp.Retry do
  def delay(job, _reason), do: min(300, 10 * (job.retry_count + 1))
end

config :kiqside, middleware: [MyApp.Logging], retry_strategy: MyApp.Retry
```

Place middleware in outermost-first order. To create consumer spans, install
`opentelemetry_api`, configure your exporter, and add `Kiqside.Tracing`.
Invalid custom delays fall back to the default retry strategy.

## Workflows

```elixir
Kiqside.Workflow.enqueue([
  {:fetch, MyApp.Fetch, [42], []},
  {:index, MyApp.Index, [42], [after: [:fetch]]},
  {:notify, MyApp.Notify, [42], [after: [:index]]}
])

Kiqside.enqueue_batch(MyApp.Index, [[1], [2]],
  success: {MyApp.Publish, []},
  failure: {MyApp.Alert, []},
  complete: {MyApp.Cleanup, []}
)
```

Use distinct names in dependency order. A forward reference fails validation
before any jobs are inserted. Failure and completion callbacks wait for all
prerequisites. The failure callback is acknowledged without running when
everything succeeds. A success-only dependent with a failed or cancelled
prerequisite goes to the dead list. Retrying a prerequisite clears its old
status. Already discarded dependants require their own replay.

## Ecto outbox

Add `ecto_sql` and a PostgreSQL driver. Execute `Kiqside.Outbox.ddl()` in
your migration's up step. Add work to the same Ecto.Multi as the domain write.

```elixir
Ecto.Multi.new()
|> Ecto.Multi.insert(:order, changeset)
|> Kiqside.Outbox.add(:receipt, MyApp.Receipt, [order_id])
|> MyApp.Repo.transaction()
```

Schedule `Kiqside.Outbox.flush(MyApp.Repo, 100)` periodically in the host.
Deliveries are immediate and deduplicated by outbox job ID for seven days.
Rows use SKIP LOCKED. Confirmed rows retain published_at. Monitor failed_at, attempts and last_error. Invalid jobs are quarantined immediately. Transient errors back off exponentially for up to ten attempts. Archive published rows according to your retention policy. To automate delivery, supervise `{Kiqside.Outbox.Publisher, repo: MyApp.Repo, interval: 1000}` after the repo. Add a unique child ID and `tenant` option per tenant.
Downstream actions must remain idempotent.

## Tenant and transport selection

```elixir
config :kiqside, tenants: ["east", "west"]
Kiqside.Tenant.run("east", fn -> MyApp.Receipt.enqueue([42]) end)
```

The default namespace remains active. Every configured tenant also runs the
configured cron entries and processors. Resolve the authorized tenant in the
host. Context is process-local and propagated to Kiqside workers. Explicitly
bind context in unrelated tasks. Keep tenant counts small enough for the
configured processor budget. The dashboard monitors its current namespace.

To share a host-managed Redix connection, configure
`adapter: Kiqside.Storage.External, connection: MyApp.Redis`.
For Cluster use `adapter: Kiqside.Storage.Cluster` and `cluster_urls` containing
all advertised Redis URLs. MOVED and ASK redirects are restricted to configured
endpoints. All keys for a namespace and tenant use one hash slot. This supports
atomic scripts across queues but limits scaling within one tenant. Keep URLs
in sync with membership. A transport outage can still cause command errors.

## Local testing

Use `mix kiqside.gen.worker MyApp.Example` to generate a worker and test.
Configure `config :kiqside, testing: :manual` in the host test environment to
avoid starting Redis. Case-level overrides use the current test process.

```elixir
use Kiqside.Testing, mode: :manual
# In a test
MyApp.Example.enqueue([42])
assert_enqueued worker: MyApp.Example, args: [42]
assert :ok = perform_job(MyApp.Example)
refute_enqueued worker: MyApp.Example
```

`:inline` executes immediately in submission order. `:disabled` drops
validated submissions. These helpers do not simulate Redis concurrency,
delivery guarantees, scheduling, or uniqueness windows. Dependency outcomes are process-local.

For integration tests use a dedicated Redis instance and set `KIQ_TEST_PG` to
an isolated PostgreSQL URL. The outbox test skips when this variable is absent.
Run the following checks separately.

```sh
export MIX_ENV=test
mix hex.audit
mix run --no-start bench/mutations.exs
mix run --no-start bench/restart.exs
mix run --no-start bench/faults.exs
mix run --no-start bench/cluster.exs
mix run bench/benchee.exs
PRELOAD=1 mix run --no-start bench/load.exs 1000000
```

The restart probe uses redis-server and redis-cli over a private Unix socket.
The fault probe uses Docker host networking on Linux and a loopback REDIS_URL
with an explicit port. Set KIQ_CLUSTER_URLS to comma-separated addresses of a
dedicated cluster. The million-job probe requires ample Redis memory and leaves
temporary result keys until their TTL expires. The mutation probe uses Muzak's
numeric mutator directly on retry logic to avoid its legacy ExUnit runner.

## Backend configuration

Set `storage: Kiqside.Storage.Postgres, repo: MyApp.Repo` and execute `Kiqside.Storage.Postgres.ddl()` in a migration. Add ecto_sql and postgrex to the host. Start the repo before accepting traffic. The backend retries polling while the repo is unavailable. ETS has no persistence. Redis remains the default. Node heartbeats and Redis memory samples are only available with Redis.

For Redis Sentinel set `sentinel: [group: "jobs", sentinels: ["redis://localhost:26379"]]` and supply `primary_options` for primary credentials. For TLS configure `rediss://` URLs and `socket_opts` with trusted CA certificates and peer verification. Apply the same policy to Sentinel and the primary. Keep all cluster replicas eligible for redirection in `cluster_urls`.

Use `max_payload_bytes` (default 1 MiB) and `max_depth` (default 64) to limit JSON. `compress_above` enables argument compression at a byte threshold. `encryption_key` accepts 32 random bytes from a secret store. AES-GCM protects arguments and outputs, leaving routing fields, tags and metadata readable. Encryption rejects plaintext. Drain old jobs and preserve the old key for retained data before changing settings. A missing key can make old deliveries unreadable. Never log arguments.

## Workflow and reliability controls

Use `Kiqside.Workflow.enqueue(steps, timeout_ms)` for a common deadline. Keep the returned index for `Kiqside.Workflow.cancel(index)` and `Kiqside.Workflow.resume(index)`. Resume replays dead jobs in order and retains their original deadlines. It cannot restore expired results, cancelled steps or a compensated transaction. Start a new workflow after reconciling those cases. Outputs are JSON values. With `pass_results: true` each prerequisite must return `{:ok, value}`. Values append to the original arguments in dependency order.

`Kiqside.Saga.enqueue([{Reserve, [id], Release, [id]}, {Charge, [id], Refund, [id]}])` compensates successful earlier steps in reverse order after a later failure. Write idempotent compensation workers. Inspect failed compensations before any manual replay.

Monitor `[:kiqside, :lease, :lost]` and reject stale `Kiqside.Worker.fence()` values at external stores. The optional Redis middleware `Kiqside.Idempotency` caches plain `:ok` returns. Its cache cannot cover crashes during a side effect. `Kiqside.Storage.Reservations.reserve_many/2` and `ack_many/1` are low-level Redis APIs for custom consumers. Each token requires lease management. Built-in processors reserve one job at a time.

Configure `alert_depth: 500` to emit `[:kiqside, :alert]` when queue depth crosses the threshold. Configure `adaptive: %{"emails" => {1, 10}}` for a dedicated queue. Every five seconds the policy adjusts local capacity by one within those bounds. Set `audit_limit` to bound dashboard operations, and `history_limit`, `dead_limit` and `result_ttl` for operational history.

## Version 4 controls

`batch_size` ranges from 1 to 100. The default 1 disables Redis and PostgreSQL coalescing.
`fair_every` periodically rotates first choice in shared priority groups.
Standalone Redis can use `redis_notifications: true`. PostgreSQL uses LISTEN
and NOTIFY. Polling remains available if a notification is missed.
`max_pending` bounds outstanding work per namespace. Override individual
tenants with `tenant_limits: %{"east" => 5000}`. The local BEAM watermark
`memory_limit_bytes` rejects new submissions under pressure. Handle
`:overloaded` and `:memory_pressure` with bounded producer retries.

`Kiqside.Runtime.set_rate("emails", 50)` changes reservations per second.
Zero disables the rate limit. `Kiqside.Runtime.entries()` lists cron IDs for
`set_cron/2`. Changes propagate on the two-second refresh. For maintenance
stop producers, call `Kiqside.ClusterControl.drain(30_000)` and confirm
`:ok` before stopping processes. A timeout can leave reservations suspended.
Call `Kiqside.ClusterControl.resume()` to clear suspension on every configured
tenant. This procedure leaves queued work pending.

## Managed workflows

`Kiqside.Flow.start([{"fetch", Fetch, [id], []}, {"notify", Notify, [id], [after: ["fetch"], match_result: "ready"]}])`
returns `{:ok, %{"id" => id, "version" => version}}`. A nonmatching branch
completes without calling its worker. The first prerequisite supplies the
comparison value. Use `Flow.step_id/2` and `requires: [job_id]` for external
dependencies. `Flow.append(id, version, steps)` rejects stale versions.
`Flow.pause/1` gates future execution. In-flight calls can finish.
`Flow.resume/1` releases the gate. `Flow.replay(id, "notify")` forks that step
and its descendants with new IDs. Reconcile external side effects first.

Use `Kiqside.Flow.status/1` and `history/1` for inspection. Live submissions on the built-in stores
commit jobs, definition and recent IDs together. The event log is separate.
A lost reply triggers a check against the recorded job IDs. For safe start
retries reuse the original request key and steps. Inspect unresolved IDs
before retrying unkeyed requests. The latest 1,000 IDs are indexed. Definitions can outlive results
and contain encoded job arguments. Protect `get/1` and storage backups.
Use the [archival procedure](UPGRADING.md#managed-workflows) before acknowledgements expire.
The default workflow retention window is seven days followed by the result
TTL. A deadline overrides this window. Expired external results cannot be
recovered by replay. Deadlines are checked before execution and do not
interrupt a worker already running.

## Encryption, isolation and monitoring

Set `keyring` to a map of binary identifiers to 32-byte keys and `active_key`
to the identifier for new writes. Distribute read keys to every node before
changing writers. Keep `encryption_key` for legacy payloads and keep prior
keys while jobs, outputs, definitions, dead letters, backups or outbox rows
can still be replayed. Routing fields, trace context and `match_result` remain
visible. Keep secrets out of those fields. `worker_breakers: %{MyWorker => {5, 30000}}`
sets a local failure threshold and cooldown in milliseconds. The Redis
idempotency middleware cannot guarantee exactly-once external effects.

Enable `json_logs: true` for structured job events. Add `opentelemetry_api`
and include `Kiqside.Tracing` in `middleware` to propagate W3C context. Set
up the exporter in your host. The Phoenix example exposes `/metrics`.
See `deploy/monitoring` for scrape configuration, alerts and Grafana JSON.
The outbox publisher periodically prunes confirmed rows older than
`outbox_retention` seconds (default seven days). Inspect failures with
`mix kiqside.outbox`. Use `mix kiqside.cleanup` for a bounded prune.

## Capacity and operations in version 5

Set `tenant_concurrency: %{"east" => 8}` for active reservations across
queues in a tenant. Set `worker_rates: %{MyApp.Send => {10, 1000}}` to
limit execution starts to ten per fixed one-second window per tenant.
Limits are shared only by nodes using the same persistent store and namespace.
`Kiqside.move(id, "default", :front)` changes ready order. Use `:back` for
normal priority. A zero count means no ready job was moved.

With `batch_size: 32`, enable `adaptive_batch: true` to vary the size
up to that limit. Dedicated queue groups can use
`adaptive: %{"default" => {1, 10}}, balance_nodes: true, scale_wait_seconds: 5`.
Each node adjusts its own processor count. The next ready job's age can
trigger growth. Queue moves mean that job may be younger than others.

Configure `alert_depth` and `alert_endpoints` with a keyword list of
`:webhook`, `:slack` or `:discord` HTTPS URLs from a secret store.
Delivery is best effort and multiple nodes can report the same crossing.
Monitor queue depth, retries, execution time, expired leases and memory.
Set Grafana and Prometheus retention to cover the desired reporting window.

For an interactive setup use `mix kiqside.setup`. Inspect a running store
with `mix kiqside.console`. Run `mix kiqside.import jobs.jsonl` to validate
a normalized file before adding `--apply`. Retain stable IDs for retries.

## Version 6 controls

`Kiqside.Runtime.create_queue("reports", 2)` requests two processors per worker
node. A tenant can add up to 64 runtime queues. Use
`Kiqside.Runtime.set_capacity("reports", 0)` to drain these processors.
Allow time for each node to refresh. Check the aggregate before scaling replicas.

For a shared worker circuit use `shared_breakers: %{MyApp.Send => {5, 30000}}`.
The second value is the cooldown in milliseconds. One probe can run after cooldown.
For per-worker retry delays configure `retry_strategy: Kiqside.Backoff` and
`retry_delays: %{MyApp.Send => {:full_jitter, 1, 30}}`.

`Kiqside.Flow.preview(steps)` validates dependencies and returns a plan without
running workers. `Kiqside.Flow.child(id, parent, steps, key)` links child roots
to the parent step. `Kiqside.Template.sequence/1` and `branch/3` build common
graphs. Use `Kiqside.Template.migrate/6` only for append-only changes.

Configure `:archive_retention` in seconds to prune archived definitions while
keeping keyed receipts. With `:audit_after` enabled, monitor
`[:kiqside, :workflow, :unresolved]` and check external outcomes before replay.
A missing result can also indicate expired history.

## Version 7 processing

Use `Kiqside.Group.enqueue("default", "team-42", [{2, Mail, [1]}, {0, Mail, [2]}])`
to order a batch by ascending rank and attach an opaque group label.
Existing queue entries retain their position. Use tenant concurrency and
pending limits to cap work across applications sharing a tenant.

Set `cron_workers: [MyApp.Digest]` on both web and worker nodes to enable
runtime schedules for trusted workers accepting an empty argument list.
Use `Kiqside.Calendar.save("digest", "0 8 * * *", "MyApp.Digest")`.
Reuse the schedule name for edits. Changes propagate on the control refresh.

Use `Kiqside.Checkpoint.pause(id)` and `resume(id)` with a cooperative worker.
On entry read its saved cursor. Call `Kiqside.Checkpoint.yield_at(cursor)`
before each chunk and return a snooze unchanged. A pause takes effect on
the next yield. Release pause entries after cancellation. Report long-running
jobs through `[:kiqside, :jobs, :slow]` and adjust `slow_job_seconds` (60 by
default). Worker VM CPU is measured against one core and may exceed 100%.

`redrive: %{MyApp.IdempotentWorker => 600}` permits one automatic replay
after ten minutes for standalone worker errors. Scans read up to 100 jobs
per page and continue from the next unprocessed entry after 250 ms. If that
entry disappears, the next sweep starts again at the head after 30 seconds.
A receipt is claimed before retry. Reconcile uncertain results manually.
Acknowledgement or eviction from the dead queue clears the individual
receipt, checkpoint and pause records. Resume any abandoned control
for an ID that was never submitted.
`job_webhook` takes an HTTPS URL for best-effort job outcome events.
Delivery uses at most 16 tasks per node. Expect drops during overload.

## Dashboard access and recovery

The Users page lists sessions and lets an administrator revoke them. Managed API keys expire after 1, 7, 30 or 90 days. Rotate older keys explicitly to apply an expiry. Environment keys follow the host configuration.

To enroll a managed account, configure the same persistent SECRET_KEY_BASE on every web replica. Use a 32-character Base32 secret generated by your password manager, add it to the authenticator, then enter the secret and current code under Users. Saving revokes open sessions. A lost encryption key prevents login with existing factors. Keep a separate recovery administrator and re-enroll affected users after a key change.

## Paging and automatic replay

Inventory pages show up to 100 redacted jobs. A page is a live view, so jobs can move between pages as queues change. Verify IDs before applying a bulk operation. The scheduled date picker filters the current page in UTC.

Automatic replay checks one page at a time. Only enable it for idempotent workers. An uncertain claim stays recorded. Check the downstream result and audit trail before a manual retry. Set `KIQSIDE_DEAD_LIMIT` to control the maximum retained job count per namespace. The default is 10,000.

## Worker controls

Use `Kiqside.Group.enqueue_ranked("team", [{0, Urgent, [1]}, {8, Digest, [2]}])` to share priority bands across batches. Configure each target queue. The default shared processor group rotates the first queue every twentieth poll. Dedicated pools reserve capacity independently. Group labels are metadata. Use separate tenants for isolated customer capacity.

Static cron options accept `timezone: "Europe/Belgrade"` when the host has configured a compatible Elixir time zone database. The bundled UTC database supports Etc/UTC. Skipped local minutes have no matching tick. Repeated wall-clock minutes have separate UTC slots.

Call `Kiqside.Checkpoint.progress(50)` to report a percentage on a worker heartbeat. A long task should return the result of `Kiqside.Checkpoint.yield_at(cursor)` when it is not `:ok`. A requested stop discards the job at the next cooperative checkpoint. Check the terminal category before manual replay. Non-cooperative workers run until completion or timeout.

Use `config :kiqside, plugins: [{MyApp.QueueObserver, []}]` to start an OTP child per live node. Subscribe to telemetry in the child and detach on termination. Kiqside.Middleware wraps individual executions.

## Long-running verification

Run `bash scripts/endurance.sh smoke` for 1,000 jobs. Use `volume` for ten million jobs and `soak` for 72 hours. Each command starts a private local Redis. Save stdout to a file and check it using `python3 scripts/endurance-report.py FILE`. A complete run must report drained as true.

### Shared queue weights

For a shared processor pool, set `config :kiqside, queue_weights: %{"high" => 3, "default" => 2, "low" => 1}` to distribute first polls in a 3:2:1 ratio. Use integer weights from 1 to 100. Omitted queues receive weight 1. A nonempty map replaces periodic rotation. Empty or blocked queues still fall through to other queues. These are polling shares per processor, so job duration and batch sizes can affect completion shares. Dedicated single-queue pools keep their configured concurrency.

## Polling and retry budgets

For shared pools set `config :kiqside, starvation_seconds: 60` to give the oldest eligible queue every other first poll once its head reaches 60 seconds. The policy samples every five seconds. Samples expire after ten seconds. A nil fair_every keeps strict priority. Capacity, pause and rate limits still apply.

```elixir
config :kiqside, retry_policies: %{"invalid_return" => :discard, "timeout" => {2, 30}}
```

This allows at most two retries spaced 30 seconds apart on timeout, subject to the job's total retry budget. Explicit retry returns keep their requested delay. `Kiqside.enqueue_coalesced(MyWorker, [42], 60)` keeps the first submission and returns `:coalesced` for duplicate worker, queue and encoded arguments within the window. Execution is still at least once.

## Operator tools

Inspect a deployment with `mix kiqside.doctor --full` and `mix kiqside.top`. Inspect a job with `mix kiqside.inspect ID`. Review the external effects before `mix kiqside.replay ID` or `mix kiqside.replay FLOW STEP`. Export selected pending jobs with `mix kiqside.export PATH --include-args ID` only to protected storage. Treat the output as sensitive.

Run `bash bench/pressure.sh` with Docker and redis-cli to exercise rejected writes, snapshot failure and simultaneous pauses in disposable containers. This checks single-host fault handling. Rehearse failover across independent hosts separately.

## Prepare release assets

Use a clean checkout of the revision that passed CI with Mix dependencies installed. Align both library versions, the dashboard dependency, host, Helm appVersion and both API documents first. Run the matching command with a **new** destination.

```sh
bash scripts/prepare-release.sh v8.0.0-rc.5 tmp/rc5-assets
# Only for a stable source revision after all four runs on that commit
bash scripts/prepare-release.sh v8.0.0 tmp/stable-assets tmp/stable-evidence
```

The script stages both Hex archives, the API document and checksums locally. Stable bundles also include the verified volume.log, stress.log, soak.log and week.log files. Attach all files to the corresponding GitHub release. The Hex publishing workflow skips prereleases and independently checks stable logs. Preparing files never publishes packages.

## Capacity checks

Run `bash scripts/check-scaling.sh` before installing the chart. Leave `queueScaling.headAgeSeconds` at zero until the external metrics adapter reports the oldest ready job age in seconds for the chosen queue. Verify the HPA targets with `kubectl describe hpa` after deployment.

Run `bash bench/live_handoff.sh` on a disposable Docker host to exercise primary loss and replica promotion. Repeat across independent failure domains before relying on production recovery times.
