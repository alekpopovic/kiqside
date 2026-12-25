# Kiqside 2.0 operations guide

## Upgrade before starting consumers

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
   `storage_only`, start version 2 workers, then resume producers.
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
Rows are locked with SKIP LOCKED and removed after Redis confirmation.
A failed batch rolls back its database deletions. Retry the flush and alert
on repeated errors. A bad payload may require operator intervention.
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
delivery guarantees, scheduling, uniqueness windows or dependency evaluation.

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
