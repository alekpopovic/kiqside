# Kiqside

![Kiqside — Background jobs for Elixir](https://raw.githubusercontent.com/alekpopovic/kiqside/main/branding/social.png)

[![Elixir CI](https://github.com/alekpopovic/kiqside/actions/workflows/ci.yml/badge.svg)](https://github.com/alekpopovic/kiqside/actions/workflows/ci.yml)
![Elixir 1.18 or later](https://img.shields.io/badge/Elixir-1.18%2B-6846ed?style=flat-square&logo=elixir)
![Redis 7 and 8](https://img.shields.io/badge/Redis-7%20%7C%208-b33236?style=flat-square&logo=redis)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16%20%7C%2017-326790?style=flat-square&logo=postgresql&logoColor=white)
[![MIT license](https://img.shields.io/badge/License-MIT-147260?style=flat-square)](https://github.com/alekpopovic/kiqside/blob/main/LICENSE)

**Run background jobs and coordinate workflows in Elixir.** Schedule a job, follow each attempt in Phoenix LiveView and recover unfinished work after a worker stops.

[Start here](https://www.alekpopovic.com/kiqside/start.html) · [Compare measurements](https://www.alekpopovic.com/kiqside/status.html) · [Open the demo](https://www.alekpopovic.com/kiqside/demo.html) · [Documentation](https://www.alekpopovic.com/kiqside/guide.html) · [Install the library](#installation) · [Benchmarks](BENCHMARKS.md) · [Brand kit](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/kiqside-brand.zip)

## Explore the release candidate

[Generate a worker](https://www.alekpopovic.com/kiqside/guide.html#worker) · [Try the API client](https://www.alekpopovic.com/kiqside/guide.html#api) · [Python, Go, TypeScript, PHP and Ruby](https://github.com/alekpopovic/kiqside/tree/main/sdk) · [Plugin catalog](https://www.alekpopovic.com/kiqside/plugins.html) · [Review upgrades](https://github.com/alekpopovic/kiqside/blob/main/UPGRADING.md) · [Development roadmap](https://github.com/alekpopovic/kiqside/blob/main/ROADMAP.md) · [Codex development plan](https://github.com/alekpopovic/kiqside/tree/main/codex)

Run `make doctor` to check local prerequisites. From the standalone dashboard press **Ctrl+K** or **⌘K** to jump to a page or filter history. Open a queue to inspect its head age, estimated drain time and recorded activity.

## Run locally

```sh
git clone https://github.com/alekpopovic/kiqside.git
cd kiqside
docker compose up -d --build --wait
```

Open [the dashboard](http://localhost:4000/login) with `admin` and `local-example-only`. The local stack also starts a worker, Redis, PostgreSQL, [Grafana](http://localhost:3000) and [Prometheus](http://localhost:9090). Use the [production configuration](https://github.com/alekpopovic/kiqside/blob/main/deploy/COMPOSE.md) for a deployment.

| | Start here | What you can do |
|:---:|---|---|
| ![Queues](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/queues.svg) | [First worker](#example) | Pick a queue, set retry limits and enqueue JSON arguments. |
| ![Workflow](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/workflow.svg) | [Workflows](#workflow-example) | Run independent steps in parallel and combine their results. |
| ![Storage](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/worker.svg) | [Architecture](ARCHITECTURE.md) | Choose Redis, PostgreSQL or volatile ETS storage. |
| ![Metrics](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/metrics.svg) | [Operations](OPERATIONS.md) | Diagnose backlogs, restore a snapshot and recover a workflow. |

Moving from another queue? Follow the [Oban and Sidekiq migration guide](MIGRATION.md). For a standalone endpoint, run the [Phoenix example](https://github.com/alekpopovic/kiqside/blob/main/examples/phoenix.exs).

## How a job runs

![Job lifecycle from submission through queueing, execution and acknowledgement](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/lifecycle.svg)

Kiqside uses **at-least-once execution**. If a worker sends an email and crashes before acknowledgement, another worker can receive the same job. Use a stable business identifier to deduplicate the email. Review the [upgrade guide](UPGRADING.md) before switching versions.

## Live dashboard

Monitor jobs, manage queue capacity and build workflows from bookmarkable
LiveView pages. The Tailwind interface supports light, dark and system themes.
The preview uses sample data.

![Kiqside dashboard showing queue depth, execution times and outcomes](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/dashboard.png)

### Try the queue simulator

![Queue simulation with a pause, resume and changing backlog](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/demo.gif)

## Installation

Add the repository to your dependencies and pin the commit for deployment.

```elixir
{:kiqside, github: "alekpopovic/kiqside"}
```

Start Redis, run `mix deps.get` and configure the application before boot.
Kiqside starts its own supervision tree. The default Redis URL is
`redis://localhost:6379`. By default five processors share queues in
priority order (`high`, `default`, `low`). Set `KIQSIDE_CONCURRENCY` to
change the shared count. Every twentieth claim rotates the first queue to limit starvation. Tune `:fair_every` to change this interval.

## Example

```elixir
defmodule MyApp.EmailWorker do
  use Kiqside.Worker, queue: :emails, max_retries: 5, timeout: 30_000

  @impl true
  def perform([user_id]) do
    MyApp.Mailer.send_welcome_once(user_id)
  end
end
```

In the host application's `config/runtime.exs`, configure the emails queue.
Explicit queues each have their own processor count and replace the shared list.

```elixir
import Config

config :kiqside,
  redis_url: System.get_env("REDIS_URL", "redis://localhost:6379"),
  namespace: "myapp:jobs",
  queues: [default: 5, emails: 2],
  workers: [MyApp.EmailWorker],
  pool_size: 4,
  rate_limits: [emails: 10],
  max_retries: 3,
  timeout: 30_000,
  shutdown_timeout: 15_000
```

Use the same namespace, queues and worker modules on every node. Configure
`workers` explicitly for releases so worker module names exist after a cold
start. Without the list, existing modules implementing Kiqside.Worker are
accepted. Restrict access to Redis to trusted producers and consumers.

```elixir
alias MyApp.EmailWorker
{:ok, job} = EmailWorker.enqueue([123], unique_for: 60)
{:ok, later} = EmailWorker.enqueue_in([124], 3600)
Kiqside.cancel(later.id)
EmailWorker.enqueue_at([125], DateTime.add(DateTime.utc_now(), 120))
EmailWorker.enqueue_bulk([[126], [127]])
EmailWorker.enqueue([128], depends_on: [job.id])
Kiqside.enqueue_batch(EmailWorker, [[129], [130]], {EmailWorker, [131]})
```

Pass lists of JSON values. Map keys and atoms become strings. Per-call options
override worker defaults. Use `queue` to route a job. The `priority` option is a
queue alias when no queue is set. Numeric priorities 0–2 select `high`, 3–6 select `default` and 7–9 select `low`. Override individual mappings with `priority_queues: %{0 => "emails"}`. Explicit queues, including worker defaults, take precedence. Unknown queues are rejected. Use `tags` (list)
and `metadata` (map) for optional context. Keep payloads and failure reasons
free of secrets.

## Execution and scheduling

* Return `:ok` to acknowledge. Exceptions, timeouts, invalid returns and
  `{:error, reason}` retry with exponential backoff starting at two seconds,
  with jitter and a one-hour cap. Exhausted jobs enter the dead list.
* `{:retry, seconds}` consumes a retry. `{:snooze, seconds}` defers without
  consuming one. `{:discard, reason}` moves a job directly to the dead list.
* Timeouts and shutdown budgets are milliseconds. The maximum timeout is one
  day. On shutdown each processor waits up to its own remaining budget.
  Reservations initially last up to 15 seconds. A five-second heartbeat renews long jobs.
  Recovery checks every second. Keep host and Redis clocks synchronized.
* `unique_for` is a window in seconds from submission, keyed by the JSON
  encoding of worker, queue and arguments. Duplicates return
  `{:error, :duplicate}`. Completion and cancellation leave the window intact.
  Bulk requests accept 1–1000 jobs and reject the entire group on duplicate.
* Dependency IDs are scoped to the namespace. A failed prerequisite sends the
  dependent job to the dead list. Missing results are checked again after one
  second. Ordinary results expire after 24 hours by default. Workflow jobs
  extend retention through the shared deadline or a default seven-day window
  plus the result TTL. See [workflow recovery](OPERATIONS.md#managed-workflows).
  Batch submission returns the success callback as the last job.
* Rate limits count reservations in configurable fixed windows across nodes.
  Boundary bursts are possible. Cron expressions use UTC and five fields.
  Each matching minute is deduplicated across nodes. Missed minutes during
  downtime are skipped. Cron uses its own uniqueness window.

```elixir
config :kiqside, cron: [{"0 9 * * 1-5", MyApp.EmailWorker, [123], []}]
```

## Operations

```elixir
Kiqside.pause(:emails)
Kiqside.stats()
Kiqside.resume(:emails)
Kiqside.retry_dead(job_id)
```

Pause prevents new reservations. Cancellation uses indexed payloads and removes the job from its queue or schedule.
Dead-letter replay searches a bounded list in pages. Only a result of
`{:ok, 1}` confirms removal or replay. Inspect dead entries with Redis
`LRANGE <namespace>:dead 0 9`. The default retention cap is 10,000 jobs. An optional
[LiveView dashboard](https://github.com/alekpopovic/kiqside/tree/main/kiqside_web)
displays job history and supports optional administrator actions.

Telemetry events use `[:kiqside, :job, event]` for `:enqueue`, `:start`,
`:stop`, `:reschedule` and `:dead`. The first two report count, the others
report duration in native units. Metadata includes id, worker, queue and retry_count.

## Deployment and upgrade

Use durable Redis persistence and a no-eviction policy. Allow EVALSHA and EVAL for Redis scripts. The Cluster adapter uses one hash slot per tenant.
A Redis outage during submission can leave the outcome unknown. Downstream
side effects need their own idempotency key. Monitor dead jobs and queue depth.

Before upgrading from v1, follow the offline conversion in [OPERATIONS.md](OPERATIONS.md).
Version 0.1 used unprefixed keys. Stop old producers and consumers before
migration. Back up Redis, inspect the old `queue:*`, `schedule` and `dead`
keys, and migrate only this application's keys into an empty namespace.
The default prefix is `kiqside:`. Confirm queue names and worker modules
before restarting. Old payloads receive the new field defaults on decode.

## Performance

[Compare nine runs in the interactive benchmark explorer](https://www.alekpopovic.com/kiqside/guide.html#runs). In a separate burst of 15,000 jobs, batching reduced Redis commands per job from 21.21 to 5.71–5.75. Batching producer writes brought this to 2.77–3.01 across three further runs with competing CPU load.

![Redis queue wait for paced and bulk submissions](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/latency.svg)

The paced test sustained 200 jobs/s with a 1.399 ms P95 queue wait. A simultaneous burst of 5,000 trivial jobs averaged 4,634 jobs/s with a P95 wait of 876 ms. Both samples used a shared development machine. [Reproduce the runs and inspect the raw data](BENCHMARKS.md).

## Development

Use an isolated Redis database. Tests select a fresh namespace per run.

```sh
mix deps.get
mix format --check-formatted
MIX_ENV=test mix compile --warnings-as-errors
mix test --cover
mix credo --strict
MIX_ENV=test mix dialyzer
mix docs
MIX_ENV=test mix run --no-start bench/load.exs 5000
```

The load script uses four producers and five processors. It verifies IDs,
drained queues and duplicates for trivial jobs. Measure your own workload
before selecting concurrency.

## Workflow example

Try `docker compose up -d redis`, then `elixir examples/phoenix.exs` and `curl -X POST http://localhost:4000/jobs`. The demo listens on loopback. For a volatile single-node queue, configure `storage: Kiqside.Storage.ETS` instead. Read the [architecture guide](ARCHITECTURE.md) for backend capabilities.

```elixir
defmodule MyApp.Sum do
  use Kiqside.Worker
  def perform(numbers), do: {:ok, Enum.sum(numbers)}
end

{:ok, steps} = Kiqside.Workflow.enqueue([
  {:left, MyApp.Sum, [1], []},
  {:right, MyApp.Sum, [2], []},
  {:total, MyApp.Sum, [], [after: [:left, :right], pass_results: true]}
])

# Once the join completes, the return value is {:ok, 3}.
Kiqside.result(steps.total.id)
```

Workers can require one map argument with `args_schema: [user_id: :integer, email: :string]`. Other supported types are `:boolean`, `:number`, `:list` and `:map`. A `before_perform(job)` hook can return `:ok` or veto execution. `after_perform(job, result)` observes the attempt. `on_retry(job, result)` and `on_discard(job, result)` run after confirmed transitions. Keep hooks short and idempotent.

## Mix tasks

Run `mix kiqside.install` and follow the printed config import. Generate modules with `mix kiqside.gen.worker MyApp.Work` and `mix kiqside.gen.workflow MyApp.Flow`. With your storage configured, run these commands from the host project. Set `KIQSIDE_TENANT` to select a configured tenant.

```sh
mix kiqside.doctor
mix kiqside.config
mix kiqside.health
mix kiqside.workers
mix kiqside.workflows
mix kiqside.workflows FLOW_ID
mix kiqside.metrics
mix kiqside.profile
mix kiqside.outbox
mix kiqside.stats
mix kiqside.queues
mix kiqside.jobs
mix kiqside.dead
mix kiqside.pause emails
mix kiqside.resume emails
mix kiqside.retry JOB_ID
mix kiqside.cancel JOB_ID
mix kiqside.benchmark
```

The benchmark reports percentiles of configuration validation and a storage probe in microseconds. The jobs command lists recent outcomes. Run `mix kiqside.migrate` only during offline maintenance.

## License

[MIT](https://github.com/alekpopovic/kiqside/blob/main/LICENSE) · [Contributing](https://github.com/alekpopovic/kiqside/blob/main/CONTRIBUTING.md) · [Security](https://github.com/alekpopovic/kiqside/blob/main/SECURITY.md)
