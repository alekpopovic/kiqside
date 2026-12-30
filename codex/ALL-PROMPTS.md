# Kiqside · All 76 task briefs

Use RULES.md once. Within each track apply the chapter to each numbered task. Select one task at a time.


# Kiqside · operating agreement

Work in the existing alekpopovic/kiqside Git checkout. The baseline for this pack is main at 8d6f0b80edd268546dc3f839d28f72c38d033ec7, reporting 8.0.0-rc.5. Read the task at the end of this brief first, then applicable repository instructions, git status, relevant code and current tests. Repository paths in the brief are anchors. Reconcile drift, preserve newer work, document differences and adapt paths. If the specific feature is already correct, deliver missing regression coverage and evidence instead of duplicating it.

Take one numbered task. The chapter is design context for that task. Respect previous API shapes, observable error semantics, optional dependencies, Redis namespaces, PostgreSQL lock order, ETS volatility and at-least-once delivery. Use Elixir/OTP and current conventions. Preserve MIT compatibility and the current multi-project repository. Add no mandatory external service to the default installation. Keep test stores disposable and isolated. No customer data, logged arguments, private packages, keys or provider credentials in artifacts. Never use a production store to validate a failure scenario.

Start with the smallest observable failure or executable expectation. Implement the smallest coherent change through public APIs. Add targeted tests for the happy path, failure, relevant concurrency boundary and compatibility. Avoid mock-only coverage for a store guarantee. Use bounded deadlines and deterministic barriers. Run affected checks and report command, observed outcome, tests run, skipped checks and why. Include docs, a read-before-write rollout, rollback boundary and telemetry when behavior changes. Do not weaken tests or change the benchmark protocol after seeing results. Prefer upstream public docs over assumptions.

Do not push, publish, send notifications, change shared infrastructure, spend money, tag or start long runs from an ordinary task. Follow the maintainer's explicit direction for approved operator work. Outside an authorized lab or release window prepare the runnable drill, mark missing evidence and leave the task pending. Only K026 establishes the reviewed, immutable release SHA. Follow the repository's one-change-per-commit practice using reviewed commits in the active branch. When asked to resume the plan, follow AGENTS.md and use the tracker CLI. Keep detailed evidence private. Do not create commits from this brief without explicit instruction.

Return a concise handoff in Serbian with task ID, files and decisions, test counts and evidence paths, residual risks, rollback, pending work and suggested next dependency. Use English for source and public documentation. Never output hidden reasoning or secrets. Status must reflect what actually ran.


# 01 · Reliability baseline

Read ROADMAP.md, ARCHITECTURE.md and the relevant workflow first. The RC5 tag and current main have different commits. Old logs may explain behavior, but cannot qualify stable. Keep work streams on reviewed feature branches off main. A separate release worktree allows the immutable candidate to run while independent work continues.

| Boundary | Observation required |
|---|---|
| Enqueue | Compare persisted IDs, business keys and accepted receipts. Timeouts may leave an unknown write. |
| Claim | Only the current unexpired reservation can finish or renew. Distinguish duplicate execution from duplicate committed effects. |
| Expiration | Recovery eventually permits progress when storage and processors are healthy. Record time to a successful successor. |
| Failure | Quota, retry, cancellation and dependency edges transition together, or report a recoverable state. |
| Upgrade | Old readers remain viable until all writers emit only supported versions. Include a snapshot restore rehearsal. |

Check actual supported versions from CI. Reference coverage includes Redis 7/8, PostgreSQL 16/17 and single-node ETS. Include mixed clients and at least two independent BEAM VMs for distributed claims. Include real PostgreSQL tests via KIQ_TEST_PG. Use test/processor_test.exs, test/distributed_test.exs and test/backend_test.exs as entry points. Typical local sequence after isolated configuration:

```sh
mix deps.get
mix format --check-formatted
MIX_ENV=test mix compile --warnings-as-errors
mix test --cover
mix credo --strict
MIX_ENV=test mix dialyzer
mix docs --warnings-as-errors
(cd kiqside_web && mix deps.get && mix test --no-start)
python3 scripts/test-endurance.py
```

Check paths and external service prerequisites before invoking scripts. Store redacted logs outside the checkout. A missing backend is a gap, never a passing integration.


# K001 · Map the live baseline and branch drift

P0 · target 8.0 · Foundation · effort high

Prerequisites — none

Local implementation. Use a disposable test environment.

## Scope

Compare the current checkout with the pinned main SHA and v8.0.0-rc.5. Inventory package versions, schema levels, queued payload readers, CI triggers, local changes and postponed work. Produce a gap ledger under tmp/kiq-review outside tracked release files.

## Read these existing files first

- `ROADMAP.md`
- `mix.exs`
- `kiqside_web/mix.exs`
- `.github/workflows/release.yml`

## Acceptance

Record actual git status, tag ancestry or missing history and paths for each workstream. Distinguish shipped code, tests only, documentation only and unknown. No version bump.

## Safety and rollback

Stop at conflicts with owner edits. Reconcile moved modules in the ledger before the next prompt.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K001`.


# K002 · Establish a reproducible development baseline

P0 · target 8.0 · Foundation · effort high

Prerequisites — K001

Local implementation. Use a disposable test environment.

## Scope

Document and exercise isolated Redis and PostgreSQL fixtures using the repository environment variables. Capture Elixir, OTP, dependency lock, locale and shell prerequisites. Add a repeatable local smoke target that refuses non-test data stores.

## Read these existing files first

- `.github/workflows/ci.yml`
- `.github/workflows/integration.yml`
- `test/test_helper.exs`
- `Makefile`

## Acceptance

Compile with warnings as errors. Run the existing worker suite, backend tests with KIQ_TEST_PG and the dashboard suite. Report skips separately and verify the no-Ecto consumer path.

## Safety and rollback

Keep slow and privileged tests opt-in. Never use a developer’s live REDIS_URL.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K002`.


# K003 · Prove reservation ownership on all engines

P0 · target 8.0 · Foundation · effort xhigh

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Build one parameterized transition trace for ready, claim A, expire, recover, claim B, stale renew and stale finish A, finish B. Compare normalized results and stored state after every transition.

## Read these existing files first

- `test/reservations_test.exs`
- `test/backend_test.exs`
- `lib/kiqside/storage/reservations.ex`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/ets.ex`

## Acceptance

Race 100 claimants, include mixed valid and expired batched acknowledgements, and verify one final transition for B with no leaked slot. Save the failing seed on mismatch.

## Safety and rollback

Inject time only through test seams. Avoid changing production clock semantics to satisfy a test.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K003`.


# K004 · Resolve simultaneous retry and quota races

P0 · target 8.0 · Foundation · effort xhigh

Prerequisites — K003

Local implementation. Use a disposable test environment.

## Scope

Reproduce an automatic redrive racing manual retry at tenant capacity minus one and at full capacity. Trace the actual admission checks for Redis scripts, SQL locks and ETS owners. Fix only demonstrated paths using an atomic store operation.

## Read these existing files first

- `lib/kiqside/admission.ex`
- `priv/lua/replay.lua`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/state.ex`
- `test/redrive_test.exs`

## Acceptance

One eligible ID admitted at most once, rejected work remains recoverable, unrelated tenant progresses, and a later replay succeeds after capacity returns. Repeat with a deferred job and a batch.

## Safety and rollback

Preserve dead payloads and existing error tuples. No process-only lock for distributed stores.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K004`.


# K005 · Exercise crash windows and downstream effects

P0 · target 8.0 · Foundation · effort xhigh

Prerequisites — K003

Local implementation. Use a disposable test environment.

## Scope

Drive worker death before effect, after effect before finish and during a lost completion reply. Use a fixture ledger with a stable business key and separate attempt IDs. Record requeue latency and count effects.

## Read these existing files first

- `lib/kiqside/execution/heartbeat.ex`
- `lib/kiqside/execution/processor.ex`
- `lib/kiqside/scheduling/recovery.ex`
- `test/reliability_test.exs`

## Acceptance

A live long job renews. An expired owner cannot remove a successor. A deliberately duplicated attempt charges the fixture once with idempotency and may run twice without it.

## Safety and rollback

Document at-least-once semantics. Do not promise exactly-once I/O or a fixed failover bound.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K005`.


# K006 · Qualify workflow recovery and migration compatibility

P0 · target 8.0 · Foundation · effort high

Prerequisites — K004, K005

Local implementation. Use a disposable test environment.

## Scope

Create a persisted RC5 workflow fixture including signal, branch, join and compensation. Restore with the candidate, replay only a suffix, then simulate missing retained inputs and a failed compensation.

## Read these existing files first

- `lib/kiqside/flow.ex`
- `lib/kiqside/workflow.ex`
- `lib/kiqside/saga.ex`
- `test/flow_test.exs`
- `test/workflow_test.exs`
- `UPGRADING.md`

## Acceptance

Ensure completed parents are reused, missing dependencies produce actionable state, reverse steps follow dependency order and a retry of the same request key cannot create a second run.

## Safety and rollback

Keep archived definitions immutable. Document the last reversible migration step and recovery from a snapshot.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K006`.


# K007 · Audit RC5 logs and disk capacity

P0 · target 8.0 · Foundation · effort high

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Improve the local preflight report for missing RC logs, low disk and stale revisions. Discover the RC tag commit with git. Treat original machine logs as optional historical inputs. Add a dry report showing expected paths and remaining checks.

## Read these existing files first

- `ROADMAP.md`
- `scripts/preflight.py`
- `scripts/endurance-report.py`
- `scripts/test-endurance.py`

## Acceptance

Test fixtures for missing, truncated, wrong revision and good logs. Record available real RC results separately from fixtures. Flag free disk at or below the roadmap threshold.

## Safety and rollback

Do not remove volumes or launch volume runs. Missing historical logs cannot substitute for stable evidence.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K007`.


# K008 · Validate API clients and plugin compatibility

P0 · target 8.0 · Foundation · effort high

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Compare both OpenAPI copies and the five clients against all current routes. Add a loopback fixture matrix covering auth scope, errors, timeouts, redirects, signals and the restricted probe. Validate both bundled plugins.

## Read these existing files first

- `sdk/README.md`
- `scripts/check-sdk.sh`
- `test/plugin_catalog_test.exs`
- `docs/openapi.json`

## Acceptance

Run bash scripts/check-sdk.sh and mix test test/plugin_catalog_test.exs with isolated dependencies. Fail on schema drift. Show clearly that these clients do not yet run jobs.

## Safety and rollback

Preserve old client signatures and probe semantics. Separate future remote execution endpoints.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K008`.


# K009 · Finish dashboard localization and keyboard paths

P0 · target 8.0 · Foundation · effort high

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Inventory every dashboard route including the 16 listed in the roadmap. Finish Serbian Latin and Croatian labels, errors and destructive confirmations. Check mobile layouts, keyboard focus and role-restricted controls.

## Read these existing files first

- `kiqside_web/lib/i18n.ex`
- `kiqside_web/test/navigation_test.exs`
- `scripts/browser/quality.cjs`
- `scripts/browser/roles.cjs`

## Acceptance

Add catalog parity and route tests, include empty state, invalid draft and missing translation fallback. Verify browser screenshots at narrow and wide sizes.

## Safety and rollback

Never expose raw arguments or admin actions through localized views. Keep English fallback.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K009`.


# K010 · Rehearse production integration without real credentials

P0 · target 8.0 · Foundation · effort high

Prerequisites — K006, K008, K009

Local implementation. Use a disposable test environment.

## Scope

Build an opt-in staging checklist and local fixtures for login claims, role mapping, alert delivery and resolution, isolated backup restore and worker image identity. Validate a synthetic canary before and after restore.

## Read these existing files first

- `deploy/host/lib/access.ex`
- `deploy/host/lib/oidc.ex`
- `scripts/check-observability.sh`
- `scripts/backup-check.sh`

## Acceptance

Check denied role, unknown issuer, test alert correlation and restored queue counts. Separate simulated and provider-backed evidence in a machine-readable report.

## Safety and rollback

Never send a real alert or touch a shared bucket from CI. Preserve existing backup retention.

## Evidence

Record a regression test, affected matrix cells and pass or skip counts. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/01-foundation.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K010`.


# 02 · Direct PostgreSQL insertion

The existing Kiqside.Outbox.add inserts an outbox record in Ecto.Multi. Delivery to the queue happens through a publisher. Preserve that pattern whenever the queue and business database lack a shared transaction. The new path is deliberately specific to a compatible Kiqside.Storage.Postgres with the same live repository, connection, prefix and dynamic-repo context.

Proposed consumer contract, subject to the live code review:

```elixir
Ecto.Multi.new()
|> Ecto.Multi.insert(:invoice, invoice_changeset)
|> Kiqside.Multi.insert(:email, MyApp.SendInvoice,
     fn %{invoice: invoice} -> [invoice.id] end, queue: :emails)
|> MyApp.Repo.transaction()
```

- Resolve args inside Multi.run. Return {:ok, job} to the named operation or {:error, reason}. A subsequent failing step rolls back the business insert and job. Bulk returns jobs in caller order or a single named failure.
- Kiqside.Storage.State currently generates callbacks via transaction/1. Inspect Postgres.perform, repo/0, query/2, notify/0 and Client.submit. Share encoding and uniqueness with normal enqueue. Explicitly select the caller's transaction. Never call the outbox publisher from inside it.
- Preserve scheduling, payload limits, namespace and any uniqueness window. Fail incompatible paths explicitly. Avoid cross-process operations while the caller owns a transaction. Use transaction-bound pg_notify or polling for wake-up. No application-level success signal before commit.
- Assert a second PostgreSQL connection cannot see uncommitted work. Collect pg_backend_pid and transaction identity with appropriate test-only instrumentation. A later rollback removes rows and releases admission capacity. Test a uniqueness conflict without leaving half a committed batch.
- Guard the module behind existing optional dependency checks. Update installation docs and run the minimal consumer job used by integration.yml.


# K011 · Specify the direct Ecto.Multi contract

P0 · target 8.0 · Native Ecto · effort xhigh

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Write failing integration tests and an API decision for Kiqside.Multi.insert/5 with literal or prior-result arguments. Define expected job value, named errors, repository identity, prefix, tenant scope and optional dependency behavior.

## Read these existing files first

- `lib/kiqside/outbox.ex`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/client.ex`
- `examples/postgres.exs`

## Acceptance

Cover Multi.run returning a job, a later failing operation, duplicate step name and wrong storage. Confirm existing Outbox.add still works. Keep this contract commit buildable with a test-first implementation slice.

## Safety and rollback

Do not silently route unsupported transactions through a second connection. Keep legacy Redis and ETS paths explicit.

## Evidence

Show observed commit, rollback and visibility, including the actual repository boundary tested. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/02-ecto.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K011`.


# K012 · Share PostgreSQL submission inside the caller transaction

P0 · target 8.0 · Native Ecto · effort xhigh

Prerequisites — K011

Local implementation. Use a disposable test environment.

## Scope

Extract the neutral prepare and persist stages. Thread the validated repo and connection context through SQL helpers without leaking process state. Use the same namespace, quota, unique key, codec, insert and transaction-scoped notification as ordinary submission.

## Read these existing files first

- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/state.ex`
- `lib/kiqside/client.ex`
- `lib/kiqside/job.ex`
- `lib/kiqside/admission.ex`

## Acceptance

Prove backend PID and transaction identity, invisibility from another connection until commit and absence after rollback. Exercise a second named repo. Verify ordinary enqueue unchanged.

## Safety and rollback

Avoid a nested rollback poisoning the parent unexpectedly. Map known failures at the named Multi step and preserve DB exceptions appropriately.

## Evidence

Show observed commit, rollback and visibility, including the actual repository boundary tested. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/02-ecto.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K012`.


# K013 · Expose typed single and bulk Multi operations

P0 · target 8.0 · Native Ecto · effort xhigh

Prerequisites — K012

Local implementation. Use a disposable test environment.

## Scope

Implement optional Kiqside.Multi entry points using Ecto.Multi.run. Resolve previous operation results inside the transaction. Validate the entire group before writing, accept only the supported repo context and preserve result order.

## Read these existing files first

- `lib/kiqside.ex`
- `lib/kiqside/client.ex`
- `lib/kiqside/outbox.ex`
- `lib/kiqside/schema.ex`

## Acceptance

Test 1 and 1000 jobs, oversized group, invalid item midway, duplicate and quota conflict. Verify no partial jobs or outbox rows. Compile without optional Ecto dependencies.

## Safety and rollback

Use a dedicated module. Keep ordinary worker functions and outbox compatibility intact.

## Evidence

Show observed commit, rollback and visibility, including the actual repository boundary tested. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/02-ecto.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K013`.


# K014 · Prove concurrent inserts and commit notifications

P0 · target 8.0 · Native Ecto · effort xhigh

Prerequisites — K013, K004

Local implementation. Use a disposable test environment.

## Scope

Use two genuinely independent database connections. Synchronize unique submissions and capacity races with barriers. Inspect committed visibility and PostgreSQL NOTIFY delivery after commit, rollback and listener restart.

## Read these existing files first

- `lib/kiqside/storage/listener.ex`
- `lib/kiqside/storage/postgres.ex`
- `test/outbox_test.exs`
- `test/distributed_test.exs`

## Acceptance

Observe exactly one accepted unique job, no pre-commit processing, no wake-up attributable to rollback and eventual polling fallback. Check tenant separation across simultaneous transactions.

## Safety and rollback

Use a separate integration database. Sandbox sharing of one connection cannot establish visibility.

## Evidence

Show observed commit, rollback and visibility, including the actual repository boundary tested. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/02-ecto.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K014`.


# K015 · Ship transactional examples and migration guidance

P0 · target 8.0 · Native Ecto · effort high

Prerequisites — K014

Local implementation. Use a disposable test environment.

## Scope

Build a runnable invoice example with prior step data and a later rollback. Explain direct same-Postgres operations, Redis plus outbox, publisher retries and stable business keys. State how telemetry distinguishes attempted and committed work.

## Read these existing files first

- `examples/postgres.exs`
- `MIGRATION.md`
- `README.md`
- `OPERATIONS.md`

## Acceptance

Run the example in a clean consumer with commit, rollback and duplicate paths. Include one mixed-backend negative test and a rollback to the outbox path after draining.

## Safety and rollback

Never dual-write the same invoice from both producers. No documentation claims of atomic external side effects.

## Evidence

Show observed commit, rollback and visibility, including the actual repository boundary tested. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/02-ecto.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K015`.


# 03 · Reproducible comparison protocol

The old same-host sample compared different stores, producer counts and completion boundaries. It cannot establish a ranking against Pro. Keep Redis and ETS as separate capacity studies. Compare same-host PostgreSQL against OSS and licensed Pro separately. Do not inspect proprietary internals. Use supported public APIs and disclose relevant defaults and enabled paid features.

## Preregister before collecting data

Freeze the commit, engine locks, PostgreSQL image and settings, store reset, CPU affinity, memory ceiling, disk class, local networking, payload, job logic, GC settings, producer schedule, worker count, transaction size, pool budget and terminal observer. Use the same logical job mix. Report actual wire bytes, table size, WAL, autovacuum, timeouts and any unavoidable difference. Separate warm-up, restore clean measurement state, sample for a fixed interval or fixed count, then drain. Keep equal persistence and success criteria. Disable neither fsync nor synchronous commit.

| Profile | Starting design | Main metric |
|---|---|---|
| Burst | 100000 IDs, four producers, 32 workers, 250 jobs per request, 256-byte logical payload | Committed jobs/s |
| Paced | 10 minutes at 70% of the slower independently calibrated rate, same client schedule | p95 ready wait |
| Retry | 5% deterministic first-attempt failures, identical backoff schedule and seed | Time to correct terminal state |
| Tenant mix | One heavy and 99 light accounts with equal budgets and arrival traces | Worst sparse-customer wait and fairness |
| Workflow | Matching fan-out, join and callback semantics where supported | Completion latency and operator recovery time |

Use at least 12 independent pairs per profile, with seeded randomized balanced AB/BA order. Run one engine at a time. Use new databases with matched schema warm-up. Capture every trial, failure and exclusion reason. Record clocks and observer overhead. Measure ready wait from eligible committed enqueue to first handler start, with an identical observer and monotonic basis. For retries report attempts, eligible wait and end-to-end latency separately. Use terminal receipts observed after commit for both, with equivalent polling and a fixture ledger. Record p50/p95/p99 and raw distributions separately. Make unsupported profiles explicit.

## JSONL analyzer

Run `python3 tools/compare.py examples/synthetic.jsonl` in this pack. A zero exit code means structurally sound input. Read candidate_for_review for the numerical decision. Each line contains exactly the example fields. Engine is kiqside, oban-oss or oban-pro. The seed is a string. Order is 1 or 2. Provide a different seed per pair. The SHA-256 of the shared signed-off workload file goes in plan_sha256. Each engine gets a stable config_sha256 excluding run-specific seeds and paths. Use a positive integer warmup_s, actual number of jobs, elapsed seconds through final drain, positive latency in milliseconds, aggregate CPU seconds, peak MiB and WAL bytes. offered_rps is an integer, zero for saturation. Review raw logs separately to validate the supplied metadata. The analyzer does not connect to databases or verify licenses.

Advisory thresholds are proposed design targets. Report ratios Kiqside / baseline. Use paired median ratios and a deterministic 10000-resample percentile bootstrap within one scenario. For saturation the lower throughput bound must exceed 1.10 and upper p95 ratio stay below 1.05. For paced tests throughput must retain at least 98% and p95 upper bound be below 0.90. Both require p99 upper bound at most 1.05, CPU/job, peak memory and WAL/job upper bounds at most 1.10, exact ID counts, zero observed lost jobs and duplicate committed effects. Check tenant fairness, retry behavior and fault data separately. Intervals are exploratory per metric, with no simultaneous coverage guarantee. Never aggregate across workload types to infer a universal result.


# K016 · Define an unbiased comparison manifest

P0 · target 8.0 · Evidence · effort high

Prerequisites — K002

Local implementation. Use a disposable test environment.

## Scope

Keep historical Redis results intact. Add a new PostgreSQL comparison harness directory and versioned manifest matching the pack comparison contract. Freeze workloads, payload bytes, concurrency, warm-up, checkpoints and thresholds before running.

## Read these existing files first

- `BENCHMARKS.md`
- `bench/comparison/run.sh`
- `bench/comparison/oban.exs`
- `bench/load.exs`

## Acceptance

Reject unequal producer counts, polling settings without disclosure, missing durability settings, stale versions, reused DB state and different completion definitions. Include a paired negative fixture.

## Safety and rollback

License-restricted packages must stay outside public source, CI logs and caches.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K016`.


# K017 · Build an isolated Kiqside PostgreSQL runner

P0 · target 8.0 · Evidence · effort xhigh

Prerequisites — K016, K013

Local implementation. Use a disposable test environment.

## Scope

Create a PostgreSQL-only workload runner using the public API, fixed-length payload and receipt ledger. Separate insertion, ready wait, execution and committed terminal observation. Sample CPU, RSS, pool wait and WAL deltas.

## Read these existing files first

- `bench/portable.exs`
- `bench/load.exs`
- `lib/kiqside/storage/postgres.ex`
- `bench/stores.exs`

## Acceptance

Run 1000 deterministic IDs with a bounded timeout. Prove no Redis connection, complete ID reconciliation and identical warm-up reset. Capture terminal evidence even if success rows are pruned.

## Safety and rollback

Use a run-scoped DB. Do not change retention or durability on a live cluster.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K017`.


# K018 · Build the matched Oban OSS runner

P0 · target 8.0 · Evidence · effort high

Prerequisites — K016

Local implementation. Use a disposable test environment.

## Scope

Resolve a current supported release and record its lockfile separately. Reuse the same worker payload and producer plan as Kiqside. Use public insertion APIs, equal pool resources, identical observation delay and completion accounting.

## Read these existing files first

- `bench/comparison/oban.exs`
- `bench/comparison/run.sh`
- `BENCHMARKS.md`

## Acceptance

Run the same smoke seed as the Kiqside harness. Verify repeatability and post-commit reconciliation. Report any unavoidable engine-specific behavior such as pruning.

## Safety and rollback

Retain the old 2.21.1 baseline under historical results only. Never compare Redis numbers as PostgreSQL parity.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K018`.


# K019 · Prepare a private licensed Pro adapter boundary

P0 · target 8.0 · Evidence · effort high

Prerequisites — K018

Local implementation. Use a disposable test environment.

## Scope

Design a local-only adapter interface for an authorized Oban Pro installation. Document comparable Pro configuration using public APIs. Accept only sanitized metadata and output records in the public harness. Keep the default test offline.

## Read these existing files first

- `bench/comparison/run.sh`
- `.github/workflows/benchmark.yml`

## Acceptance

An absent license yields unavailable, never a synthetic Pro score. Verify a dummy adapter fixture exercises the interface with an unmistakable synthetic marker. Check the public checkout has no private dependency.

## Safety and rollback

Do not fetch, bundle or emulate paid source or place credentials in the repository.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K019`.


# K020 · Pair, randomize and analyze trials

P0 · target 8.0 · Evidence · effort xhigh

Prerequisites — K017, K018, K019

Local implementation. Use a disposable test environment.

## Scope

Implement paired AB and BA order, reproducible seeds, disposable DB reset, warm-up, measurement and cooldown. Add the pack analyzer or equivalent to the new harness. Preserve raw samples and test plan hashes.

## Read these existing files first

- `bench/comparison/run.sh`
- `bench/comparison/samples.json`
- `BENCHMARKS.md`

## Acceptance

Run synthetic positive, mismatch, loss, tail regression, duplicate seed and insufficient sample scenarios. Produce per-workload paired confidence intervals. Smoke trials remain non-qualifying.

## Safety and rollback

No pooling across workloads. Invalidate the pair on environmental drift and record excluded trials.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K020`.


# K021 · Run dedicated PostgreSQL vs Oban OSS trials

P0 · target 8.0 · Evidence · effort xhigh

Prerequisites — K020, K014

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Use isolated equal resources and the frozen plan. Measure saturated producer bursts, paced traffic, retry-heavy and mixed tenant cases. Collect at least 12 pairs per selected profile and compare a clean revision to the pinned OSS version.

## Read these existing files first

- `BENCHMARKS.md`
- `bench/pressure.sh`
- `.github/workflows/benchmark.yml`

## Acceptance

Archive manifest, pair rows, analyzer JSON, traces of outliers, failed attempts and all raw checksums. Report tail latency, throughput, resource costs and correctness, including every loss.

## Safety and rollback

A failed target is an honest result. Pin the new revision and repeat impacted runs after tuning.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K021`.


# K022 · Run a licensed Pro comparison

P0 · target 8.0 · Evidence · effort xhigh

Prerequisites — K020, K014

Licensed benchmark only. Require an authorized real Pro installation and approved lab before collecting any results.

## Scope

On licensed isolated infrastructure repeat the paired protocol against the real Pro engine. Match global capacity, queue partitioning and enabled features for the common profile. Record actual versions, knobs and license-permitted disclosure scope.

## Read these existing files first

- `BENCHMARKS.md`
- `bench/comparison/oban.exs`

## Acceptance

Reconcile unique effects, compare committed throughput, p95 and p99, and attach redacted raw report references. Include profiles where Pro wins. Keep unsupported features outside aggregate scores.

## Safety and rollback

If unavailable leave this task blocked without delaying OSS work. No comparative marketing from a mock or OSS result.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K022`.


# K023 · Profile hot paths and bound regressions

P0 · target 8.0 · Evidence · effort xhigh

Prerequisites — K020, K006

Local implementation. Use a disposable test environment.

## Scope

Build a repeatable profile capturing queue selection cost, lock wait, acknowledgment batch latency, reductions, memory and query plans. Choose one measured bottleneck and implement the smallest reversible improvement, or record measured justification for no change.

## Read these existing files first

- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/execution/batch.ex`
- `priv/lua/bulk_reserve.lua`
- `bench/pressure.sh`

## Acceptance

Compare before and after on identical seeds. Require correctness traces from K003 and K004, no material tail regression and bounded memory under slow consumers.

## Safety and rollback

Avoid unbounded prefetch, relaxed persistence or removal of ownership checks. Gate speculative paths behind an off switch.

## Evidence

Include the shared workload fingerprint, baseline version and a record of all mismatches. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/03-benchmark.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K023`.


# 04 · Stable qualification runbook

The roadmap placed stable and Hex publication on hold. Preserve that state unless the maintainer explicitly reopens qualification. Use a clean, dedicated release checkout. Run the tracker from the development checkout. Keep its progress changes, lab evidence and unrelated edits outside the frozen release worktree. Follow scripts/prepare-release.sh and .github/workflows/release.yml as the source of truth. Do not silently weaken their checks.

1. Review the RC5 findings. Verify three mix.exs versions, dashboard core constraint, chart appVersion, both OpenAPI files, supported SDKs, tests and clean-install recipe. Build a dry RC in an isolated path. Check disk headroom, CPU, memory, log rotation and available time.
2. Freeze the final stable commit, including version metadata. Retain its full hash. A change, even to docs on this commit, requires new evidence. Create a fresh absolute directory outside the repository. Use the following Bash fragment once per authorized mode on dedicated capacity. Set MODE to volume, stress, soak or week as assigned. Never reuse an existing destination.

```bash
set -euo pipefail
: "${EVIDENCE:?absolute new evidence directory outside checkout}"
: "${FROZEN:?reviewed full SHA}"
case "${MODE:?}" in volume|stress|soak|week) ;; *) exit 2 ;; esac
test -z "$(git status --porcelain)"
test "$(git rev-parse HEAD)" = "$FROZEN"
test -d "$EVIDENCE"
set -o noclobber
bash scripts/endurance.sh "$MODE" >"$EVIDENCE/$MODE.log" 2>"$EVIDENCE/$MODE.stderr"
test "$(git rev-parse HEAD)" = "$FROZEN"
test -z "$(git status --porcelain)"
python3 scripts/endurance-report.py --revision "$FROZEN" "$EVIDENCE/$MODE.log"
```

3. Validate volume 10M, stress 100M, soak 72h and week 7d. The native script uses ephemeral Redis without durability. It tests endurance only. PostgreSQL durability and failover need separate evidence. Inspect server health and memory trends alongside parser output. A crash or truncated run starts a fresh attempt. Preserve all failures.
4. After all four, in the same clean checkout use a previously nonexistent STAGE directory and the reviewed VERSION with leading v.

```bash
python3 scripts/endurance-report.py --release --revision "$FROZEN" "$EVIDENCE"/{volume,stress,soak,week}.log
bash scripts/prepare-release.sh "$VERSION" "$STAGE" "$EVIDENCE"
(cd "$STAGE" && sha256sum -c SHA256SUMS)
```

5. Review package contents and install locally. Verify the image and release assets. The maintainer controls the protected environment, tag and release. Publishing the non-prerelease on GitHub invokes Hex publication. Attach native logs before that event. Do not retry a partial publish without verifying both packages. Follow with a clean Hex install, first worker, dashboard and rollback test.

Reuse the whole procedure on a new revision for each later stable line. One tracker instance records one initial v8.0 freeze. Record additional release runs in new evidence directories under their own release manifests.


# K024 · Rehearse the release pipeline locally

P0 · target 8.0 · Stable release · effort high

Prerequisites — K007, K010, K015, K023

Local implementation. Use a disposable test environment.

## Scope

Validate candidate versions in core, dashboard, host, chart and both API documents. Check package inclusion and restrictive file lists, build an RC in an isolated clean checkout and install both artifacts in a sample Phoenix app.

## Read these existing files first

- `scripts/prepare-release.sh`
- `.github/workflows/release.yml`
- `deploy/host/mix.exs`
- `deploy/kiqside/Chart.yaml`

## Acceptance

Prove mismatched version, stale OpenAPI, dirty tree and incomplete evidence fail before staging. Run dashboard smoke with consumer dependencies and inspect artifacts for secrets.

## Safety and rollback

Dry build only. Publishing a GitHub stable release currently triggers Hex and must remain a separate operator action.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K024`.


# K025 · Validate production-like staging

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K024

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Use approved independent hosts and a staging namespace. Exercise Redis and PostgreSQL failover, metrics-driven HPA, OIDC role denial, test alert recovery and isolated backup restore from a dedicated prefix. Capture each as an independent check.

## Read these existing files first

- `ROADMAP.md`
- `scripts/check-scaling.sh`
- `bench/postgres_failover.sh`
- `bench/sentinel.sh`
- `scripts/backup-upload.sh`

## Acceptance

Record elapsed failover, stale owner outcomes, potential duplicate effects, HPA events, restoration reconciliation and teardown of only lab resources. Preserve blocked checks individually.

## Safety and rollback

No production traffic, real customer data or changes to a shared identity provider. Stop on ambiguous scope.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K025`.


# K026 · Freeze the stable source revision

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K024, K021, K025

Review checkpoint. Prepare the decision record and report any missing human evidence.

## Scope

Prepare reviewed release notes and matching stable metadata in a dedicated release worktree. Have the maintainer designate the final clean commit after review. Record the full SHA, toolchains, frozen build inputs and four fresh evidence destinations.

## Read these existing files first

- `ROADMAP.md`
- `.github/workflows/release.yml`
- `scripts/prepare-release.sh`
- `CHANGELOG.md`

## Acceptance

Detect a dirty tree and mismatched version across every project. Confirm CI against the exact candidate. Archive the plan outside the checkout. No commit edits during K027–K032.

## Safety and rollback

The prior stable hold remains until explicitly lifted. Any source change after freeze requires a new freeze and new logs.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K026`.


# K027 · Run ten million jobs on the frozen revision

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K026

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Execute volume once on the authorized isolated runner after checking existing logs, disk and CPU budget. Capture unmodified stdout, separate stderr, timing and machine manifest using the release guide.

## Read these existing files first

- `scripts/endurance.sh`
- `bench/endurance.exs`
- `scripts/endurance-report.py`

## Acceptance

Require exactly 10000000 validated completions, final drain and passing revision check. Record peak memory and p95 trajectory outside the checkout.

## Safety and rollback

Preserve failed attempts separately. Never append to an old log.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K027`.


# K028 · Run one hundred million jobs

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K027

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Run stress with the same immutable revision and a fresh temporary store. Monitor memory, disk, throughput and lease expiries over time. Keep stderr out of the evidence stream.

## Read these existing files first

- `scripts/endurance.sh`
- `bench/endurance.exs`
- `scripts/endurance-report.py`

## Acceptance

Verify 100000000 completions with contiguous windows and clean final drain. Compare steady-state memory against the volume run and investigate growth.

## Safety and rollback

A stopped or partial run is not a pass. Rerun only in a new directory.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K028`.


# K029 · Run the seventy-two hour soak

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K027

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Start the soak profile on reserved capacity. Log external resource samples and wall time without modifying the captured job stream. Preserve time-series artifacts and toolchain versions.

## Read these existing files first

- `scripts/endurance.sh`
- `bench/endurance.exs`
- `scripts/endurance-report.py`

## Acceptance

Validate at least 259200 seconds through the repository parser, contiguous progress and final drain. Report latency drift, GC and resource spikes.

## Safety and rollback

No accelerated time, stitched logs or co-located stress jobs on the same resources.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K029`.


# K030 · Run seven-day endurance qualification

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K029

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Run week in a persistent isolated session with monitoring for disk pressure and interruptions. Track daily memory, scheduler utilization and backlog. Keep workload defaults untouched.

## Read these existing files first

- `scripts/endurance.sh`
- `bench/endurance.exs`
- `scripts/endurance-report.py`

## Acceptance

Require at least 604800 seconds, passing full-SHA verification and final drain. Analyze every anomaly including clock changes or missing samples.

## Safety and rollback

No reuse of RC5 data. Restore capacity after collecting immutable evidence.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K030`.


# K031 · Verify four logs and stage exact tarballs

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K028, K030

Review checkpoint. Prepare the decision record and report any missing human evidence.

## Scope

Validate all four original logs against the frozen SHA and stage a fresh stable release directory. Inspect tar contents, checksums, host dependency resolution and reproducibility. Test both packages from a new application.

## Read these existing files first

- `scripts/prepare-release.sh`
- `scripts/endurance-report.py`
- `.github/workflows/release.yml`

## Acceptance

Reject swapped modes, missing logs and SHA mismatch. Record digests, full frozen revision, clean-install transcript, smoke and previous-version rollback procedure.

## Safety and rollback

Do not write a tag, create a public release or regenerate evidence on a different revision.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K031`.


# K032 · Publish and verify both Hex packages

P0 · target 8.0 · Stable release · effort xhigh

Prerequisites — K031

Maintainer-only publication. Prepare the checklist and verify evidence. Do not publish automatically.

## Scope

Prepare the final operator checklist for the exact tested tag, draft assets and protected Hex environment. Only the explicitly authorized maintainer publishes the stable release. Observe the existing workflow, core first, dashboard second.

## Read these existing files first

- `.github/workflows/release.yml`
- `.github/workflows/image.yml`
- `UPGRADING.md`

## Acceptance

Verify registry versions, fresh consumer install, docs, image provenance and scan, migration and first job. Document partial publication recovery by checking existing registry state before any retry.

## Safety and rollback

No automatic publication. Never replace an immutable package or expose HEX_API_KEY. Use a forward patch for released defects.

## Evidence

Record tested SHA, runner, exact commands, attempt identifier and evidence checksums. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/04-release.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K032`.


# 05 · Remote execution v1

Existing SDKs expose host control and diagnostic routes. Their role stays intact. Add worker capabilities for Ruby, Go, Python and server-side TypeScript over authenticated HTTPS. Keep PHP as a control client. The host mediates the storage interface. Start with short bounded long polling. Do not add a mandatory broker. The protocol below is a proposed design, to be validated and versioned in K033.

| Operation under /v1/remote | Effect | Required scope |
|---|---|---|
| POST /jobs | Create one validated job with a typed descriptor and Idempotency-Key | enqueue |
| POST /sessions | Register supported types and bounded in-flight credits | claim |
| POST /claims | Claim up to remaining credit, empty response on timeout | claim |
| POST /leases/{id}/heartbeat | Extend only current owner, optionally report progress | heartbeat |
| POST /leases/{id}/finish | Commit terminal or retry outcome, return repeatable receipt | finish |
| POST /sessions/{id}/drain | Refuse new work, honor existing grants within deadline | claim |
| GET /jobs/{id} | Redacted state in caller scope | read |

A worker declares supported names such as invoices.render.v1. Resolve an authenticated principal to one tenant and queue grant. A caller-supplied tenant field cannot grant access. The server maps an approved logical type to a registered wrapper. JSON IDs are strings, timestamps are UTC, durations use explicit units. Prefer a 64 KiB starting envelope ceiling and align with existing smaller limits. No arbitrary module dispatch. Provide a discovery document with the supported range, deadlines and limits.

## Ownership

1. Bind the principal, tenant, session, job, attempt, opaque lease ID, generation, authority epoch and server deadline in a durable claim. An unaddressed lost claim may expire, so bound credit and make claim request retries safe. Keep the storage token private.
2. The server is the clock authority. Use the monotonic remaining time received at claim, renew independently of handlers, stop requesting work on drain. A disconnected handler may still perform external I/O. Use stable application idempotency keys across attempts and prove ledger behavior.
3. Match duplicate finish against its scoped receipt before evaluating expiry. The same request returns the original result. A different payload conflicts. An expired or superseded lease without a matching receipt cannot finish. Commit receipt and transition atomically using same-slot scripts or a SQL transaction. Declared receipt retention must cover the reconnect window.
4. Map malformed input to 400, auth failures to 401/403, conflict or stale generation to 409, expired lease to 410, limit to 429 with Retry-After and unavailable storage to 503. Treat an uncertain write via receipt lookup. Log only scrubbed IDs and coarse reasons. Encode stable machine codes in OpenAPI.
5. Keep legacy routes stable. Test against specs/remote-cases.json and current schema. Real service integration is required in addition to client vectors. Stop new admission, drain old descriptors and keep compatible readers until rollback is safe.


# K033 · Define remote worker protocol v1

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K008, K014

Local implementation. Use a disposable test environment.

## Scope

Define a versioned job type registry and explicit remote queue mode. Start from the pack state machine. Decide supported envelopes, lease ownership, server time, idempotent requests, maximum bytes, capability negotiation and result schema.

## Read these existing files first

- `lib/kiqside/job.ex`
- `lib/kiqside/worker.ex`
- `sdk/README.md`
- `docs/openapi.json`
- `deploy/host/lib/host.ex`

## Acceptance

Round-trip canonical fixtures with Unicode, long IDs and unknown optional fields. Reject incompatible versions and invalid type names. Verify existing eight host routes unchanged.

## Safety and rollback

External input must resolve through bounded allowlists. Never turn user strings into atoms or executable modules.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K033`.


# K034 · Introduce a safe remote job representation

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K033

Local implementation. Use a disposable test environment.

## Scope

Use a registered Elixir wrapper and a versioned remote descriptor. Validate job type, schema version, arguments and result limits. Route only to dedicated remote queues that ordinary processors cannot claim.

## Read these existing files first

- `lib/kiqside/job.ex`
- `lib/kiqside/codec.ex`
- `lib/kiqside/execution/executor.ex`
- `lib/kiqside/execution/processor.ex`
- `lib/kiqside/config.ex`

## Acceptance

Existing payloads decode unmodified, unknown types receive a stable error, local workers never execute a remote job and a disabled remote mode leaves existing queues unchanged.

## Safety and rollback

Deploy readers before producers. Drain remote queues before disabling compatibility code.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K034`.


# K035 · Implement tenant-scoped remote authorization

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K033

Local implementation. Use a disposable test environment.

## Scope

Define separate enqueue, claim, heartbeat, finish and read permissions per worker identity, tenant and queue. Bind claims to authenticated sessions, add bounded rate controls and redact tokens from telemetry.

## Read these existing files first

- `deploy/host/lib/access.ex`
- `deploy/host/lib/throttle.ex`
- `deploy/host/lib/host.ex`
- `deploy/host/test/access_test.exs`

## Acceptance

Exercise permission matrix, expired session, rotated credentials, denied cross-tenant operations and least-privilege monitoring. All denied operations leave storage unchanged.

## Safety and rollback

Default remote routes off. Keep dashboard users and diagnostic credentials separate.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K035`.


# K036 · Add durable idempotent enqueue

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K034, K035

Local implementation. Use a disposable test environment.

## Scope

Accept a versioned request key scoped to tenant, type and caller. Persist the fingerprint and job identity atomically with admission in each supported durable backend. Return the prior receipt on an identical retry.

## Read these existing files first

- `lib/kiqside/client.ex`
- `lib/kiqside/admission.ex`
- `priv/lua/insert.lua`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/meta.ex`

## Acceptance

Concurrent duplicate calls produce one accepted job. Same key with different arguments conflicts. Quota rejection leaves no phantom receipt. Simulate a lost reply and restart.

## Safety and rollback

Document expiry and delayed replay beyond the window. ETS may be explicitly unsupported for remote production.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K036`.


# K037 · Claim remote leases and renew ownership

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K036, K005

Local implementation. Use a disposable test environment.

## Scope

Implement bounded claim with session credit, deadline and cancellation. Bind the receipt, lease generation, store token and tenant in one durable transition. Renew only the live owner using server time.

## Read these existing files first

- `lib/kiqside/storage/reservations.ex`
- `lib/kiqside/execution/heartbeat.ex`
- `lib/kiqside/storage/postgres.ex`
- `priv/lua/reserve.lua`
- `priv/lua/recover.lua`

## Acceptance

Two clients racing obtain one job, wrong owner cannot renew, a slow poll cannot exceed credit and a disconnected worker stops receiving lease extensions. Demonstrate expiry and reclaim on both durable stores.

## Safety and rollback

Never rely on a process-local session map as the sole fence. Do not send storage tokens or DB credentials to clients.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K037`.


# K038 · Commit remote outcomes safely

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K037

Local implementation. Use a disposable test environment.

## Scope

Implement success, retryable failure, discard and snooze using the existing transition policy. Atomically store a short-lived receipt for duplicate finish. Integrate progress, result TTL, dependency release and audit events.

## Read these existing files first

- `priv/lua/finish.lua`
- `lib/kiqside/execution/retry.ex`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/result.ex`
- `lib/kiqside/monitoring/history.ex`

## Acceptance

A lost success reply returns the same receipt on retry. A conflicting outcome fails. A superseded generation cannot overwrite the new attempt. A joined workflow runs once after acknowledgment.

## Safety and rollback

Keep retry scheduling server-side and count attempts consistently. Preserve external idempotency requirements.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K038`.


# K039 · Deliver the host API and conformance service

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K038

Local implementation. Use a disposable test environment.

## Scope

Publish the remote contract in both OpenAPI copies with example envelopes and stable error codes. Add a local fixture server, real host integration suite, session drain and bounded long-poll timeouts.

## Read these existing files first

- `deploy/host/lib/host.ex`
- `docs/openapi.json`
- `deploy/host/priv/openapi.json`
- `scripts/check-sdk.sh`

## Acceptance

Run all protocol cases against Redis and PostgreSQL. Reject unsupported methods and oversized data. Check all legacy SDK routes and consumer compilation without host dependencies.

## Safety and rollback

Require explicit enablement, authenticated transport outside loopback and request budgets. Keep client libraries free of direct datastore access.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K039`.


# K040 · Implement Python workers

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K039

Local implementation. Use a disposable test environment.

## Scope

Add a bounded asyncio worker with a handler registry, cooperative shutdown, reconnect jitter and independent lease renewal. Isolate blocking work and document process mode for CPU-bound tasks.

## Read these existing files first

- `sdk/python/kiqside.py`
- `sdk/python/test_client.py`
- `sdk/test_http.py`

## Acceptance

Test signal shutdown, cancelled coroutine, delayed heartbeat, structured retry and lost finish response against shared vectors and live host. Preserve synchronous client behavior.

## Safety and rollback

Cancel or isolate a handler after lease loss. Suppress stale results even when cancellation is cooperative.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K040`.


# K041 · Implement Go workers

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K039

Local implementation. Use a disposable test environment.

## Scope

Add typed handlers using context.Context, a bounded goroutine pool and per-attempt cancellation. Separate renewal from handler execution and close idle requests on drain.

## Read these existing files first

- `sdk/go/client.go`
- `sdk/go/client_test.go`
- `sdk/go/go.mod`

## Acceptance

Run go test -race ./... in sdk/go. Test panic containment, session expiry, result serialization, lease loss and no goroutine growth over repeated reconnects.

## Safety and rollback

Preserve public client API and existing module path. No unbounded queue of claimed jobs.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K041`.


# K042 · Implement Ruby workers

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K039

Local implementation. Use a disposable test environment.

## Scope

Add a block-based handler registry, bounded thread pool with independent HTTP connections, monotonic renewal timers and TERM drain. Include a Rails executor wrapper example with database connection release.

## Read these existing files first

- `sdk/ruby/kiqside.rb`
- `sdk/ruby/test.rb`
- `sdk/test_http.py`

## Acceptance

Exercise concurrent handlers, an exception before response, replayed finish, shutdown during a long job and a Rails lifecycle fixture. Validate released connections.

## Safety and rollback

Cancellation must not kill threads inside unrelated application transactions. Use a process isolation option for hard deadlines.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K042`.


# K043 · Implement TypeScript workers

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K039

Local implementation. Use a disposable test environment.

## Scope

Build a Node worker with typed JSON handlers, AbortSignal deadlines, bounded promises and optional worker_threads for CPU work. Keep IDs as strings and validate unknown payloads at runtime.

## Read these existing files first

- `sdk/typescript/client.ts`
- `sdk/typescript/test.cjs`
- `sdk/test_http.py`

## Acceptance

Test event-loop delay, deadline cancellation, rejection handling, retry-after and a finish receipt after reconnect. Check the compiled client on the supported Node matrix.

## Safety and rollback

No browser credential or untrusted dynamic import. Preserve existing server-side SDK methods.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K043`.


# K044 · Cross-language failure and compatibility suite

P1 · target 8.1 · Remote workers · effort xhigh

Prerequisites — K040, K041, K042, K043

Local implementation. Use a disposable test environment.

## Scope

Run all four runtimes against one disposable host on each durable backend. Include a mixed-language fan-out and Elixir join. Add compatibility checks for the existing PHP control client without promising PHP worker support.

## Read these existing files first

- `scripts/check-sdk.sh`
- `.github/workflows/integration.yml`
- `sdk/php/Client.php`
- `scripts/browser/roles.cjs`

## Acceptance

Kill one child mid-job, rotate a test credential, restart host, replay a receipt and reconcile per-language outcomes, unique business effects and lease leaks. Verify previous minor clients.

## Safety and rollback

Make language images reproducible and opt-in where costly. Collect metadata only, never argument bodies.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K044`.


# K045 · Expose worker health and safe canary rollout

P1 · target 8.1 · Remote workers · effort high

Prerequisites — K044

Local implementation. Use a disposable test environment.

## Scope

Add counts by bounded runtime family, active sessions, renewal failures, drain status and protocol versions. Design a one-queue canary with admission stop, in-flight drain and fallback producer routing.

## Read these existing files first

- `kiqside_web/lib/pages/infrastructure.ex`
- `kiqside_web/lib/pages/queues.ex`
- `lib/kiqside/monitoring/metrics.ex`
- `deploy/monitoring/grafana.json`

## Acceptance

Simulate obsolete clients, missing heartbeat and partial deploy. Ensure no unbounded job, actor or tenant labels and no role can inspect another tenant’s data.

## Safety and rollback

Document a rollback preserving queued descriptors and old readers. Publish no SDK from CI by default.

## Evidence

List protocol cases, server and client versions tested, unsupported operations and cleanup of leases. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/05-remote.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K045`.


# 06 · Tenant lifecycle and fairness

Kiqside.Application currently starts configured tenant groups from a static list. Kiqside.Tenant.run uses process-local binding and checks configured IDs. Tenant-specific cron, archival, wake signals and runtime state make permanent process groups per customer expensive. Preserve static mode and the nil namespace. Dynamic mode is optional.

Proposed record fields are opaque tenant_id, generation, desired_state, routing_partition, quota_version, outstanding_cap, active_cap, weight, home_region, updated_at and audit_ref. Persist per-node observation separately. Use compare-and-swap transitions with an explicit request ID. Introduce provisioning, active, suspending, suspended, draining and archived states. Suspended stops claims and new submissions. Draining stops admission but allows defined pending work to finish. Define the disposition of future timers and pending approvals before archive. Retain tombstones. Require monotonically increasing generation on reactivation.

- Reconcile snapshots after gaps. Reject stale admission and descriptor generation at the storage boundary. A control change is complete only when the effective store version is observed. Handle Redis control and tenant slots as distinct failure domains.
- Keep independent caps for resident tenant groups, global active work, accepted outstanding jobs, worker starts and memory pressure. Dormant tenants need a durable next-due index or bounded sweeper. Recheck the authoritative version before execution.
- Test one noisy producer against sparse accounts. Measure p95 ready wait, maximum eligible delay, service share versus weight and over-quota rejection. Report both active and registered tenants. Include runtime rebinds, old tasks, cron deduplication, nil context and outbox retries. A Redis hash tag gives slot affinity, not complete resource isolation.


# K046 · Specify online tenant lifecycle

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K004, K014

Local implementation. Use a disposable test environment.

## Scope

Map static tenant enumeration and process-local context propagation across scheduling, outbox, storage and admin. Design a durable catalog with desired state, observed generation, execution budget, owner and tombstone.

## Read these existing files first

- `lib/kiqside/application.ex`
- `lib/kiqside/tenant.ex`
- `lib/kiqside/runtime.ex`
- `lib/kiqside/cluster_control.ex`

## Acceptance

Provide model tests for create, repeat, update conflict, suspension, drain, archive and restart. Explicitly handle the default namespace and legacy config imports.

## Safety and rollback

Use a bounded pool for large catalogs. Do not instantiate every processor group on every node for every customer.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K046`.


# K047 · Build durable versioned tenant catalog

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K046

Local implementation. Use a disposable test environment.

## Scope

Implement create-if-absent and compare-and-swap updates with tenant generation and idempotency. Scope Redis catalog operations to a control slot. Separate cross-slot execution using versioned reconciliation. Use transactional SQL for PostgreSQL.

## Read these existing files first

- `lib/kiqside/storage/meta.ex`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/schema.ex`
- `lib/kiqside/storage/cluster.ex`

## Acceptance

Two concurrent creates converge, stale update fails, a restart preserves disabled state and missing backing store fails closed for changes. Test tombstone reuse and existing static names.

## Safety and rollback

Never assume multi-key Redis operations are atomic across slots. Provide export and safe catalog rollback.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K047`.


# K048 · Start and drain supervised tenant groups

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K047

Local implementation. Use a disposable test environment.

## Scope

Introduce a bounded DynamicSupervisor and registry reconciler with an explicit active tenant budget. Reuse existing children for runtime queues, policies and cron. Add idle eviction with a durable wake path for future scheduled work.

## Read these existing files first

- `lib/kiqside/application.ex`
- `lib/kiqside/tenant.ex`
- `lib/kiqside/supervisor.ex`
- `lib/kiqside/runtime.ex`

## Acceptance

Create and suspend tenants without reboot, crash the reconciler, restart a node and verify no duplicate child sets. Verify timers and cron progress after idle eviction with no inbound jobs.

## Safety and rollback

Keep static mode as the default migration path. Never evict active work or lose scheduled wakeups.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K048`.


# K049 · Propagate tenant generations across paths

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K048

Local implementation. Use a disposable test environment.

## Scope

Replace stale config-only enumeration with consistent snapshots. Explicitly propagate tenant and generation through tasks, HTTP, outbox, telemetry, archival, cron, dashboard and background publishers. Reject stale sessions.

## Read these existing files first

- `lib/kiqside/tenant.ex`
- `lib/kiqside/outbox.ex`
- `lib/kiqside/cluster_control.ex`
- `lib/kiqside/scheduling/cron.ex`

## Acceptance

Exercise pooled process reuse, a failed nested context switch, retired tenants with pending outbox rows and a node missing a change. Check no cross-tenant result or metadata access.

## Safety and rollback

Restore previous process context on every exit. Quarantine unresolved ownership for operator reconciliation.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K049`.


# K050 · Enforce quotas and fair shared scheduling

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K049

Local implementation. Use a disposable test environment.

## Scope

Apply quota version and active budget atomically at admission and reservation. Add bounded weighted deficit scheduling for runnable tenants within a pool. Include scheduled work, redrive and bulk claims in the accounting.

## Read these existing files first

- `lib/kiqside/admission.ex`
- `lib/kiqside/queues.ex`
- `lib/kiqside/execution/processor.ex`
- `lib/kiqside/storage/postgres.ex`
- `priv/lua/bulk_reserve.lua`

## Acceptance

Drive a hot tenant alongside 99 sparse tenants. Report maximum ready wait, per-tenant share, memory and refused counts. Shrinking a cap blocks new claims without killing existing owners.

## Safety and rollback

Keep hard limits independent of fairness weights. Never discard backlog on plan downgrade.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K050`.


# K051 · Add tenant administration and audit

P1 · target 8.2 · Dynamic tenants · effort high

Prerequisites — K050, K035

Local implementation. Use a disposable test environment.

## Scope

Add scoped API, CLI and dashboard actions for preview, create, quota change, suspend, drain, resume and archive. Require expected revision, reason and audit identity. Include reversible dry-run output.

## Read these existing files first

- `deploy/host/lib/access.ex`
- `kiqside_web/lib/admin.ex`
- `lib/kiqside/monitoring/inventory.ex`
- `lib/mix/tasks/kiqside.tools.ex`

## Acceptance

Check stale writes, missing roles, invalid quotas and archive with active claims. Verify pagination, role-based redaction and accurate node convergence indicators.

## Safety and rollback

No administrative hard-delete. Keep archive metadata sufficient for rollback.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K051`.


# K052 · Qualify tenant churn at scale

P1 · target 8.2 · Dynamic tenants · effort xhigh

Prerequisites — K051, K044

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Run staged 10, 100 and 1000 registered tenant profiles, with a capped active set, four worker runtimes and high-cardinality queue churn. Inject one unavailable catalog replica in the lab.

## Read these existing files first

- `bench/mutations.exs`
- `test/tenant_test.exs`
- `test/tenant_metrics_test.exs`
- `test/distributed_test.exs`

## Acceptance

Report convergence, BEAM memory per active and dormant tenant, scheduler lag, fairness and lifecycle audit counts. Zero observed namespace leaks or admitted duplicate owners is mandatory.

## Safety and rollback

Declare only measured support limits. Retain a smaller validated tier if the target exceeds the memory budget.

## Evidence

Include convergence timing, resource budgets and tenant isolation evidence. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/06-tenants.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K052`.


# 07 · Scaling design

Existing Kiqside.Policy, Runtime, Helm HPA and Prometheus output are starting points. Keep them working with new modes disabled. Choose either fixed replicas with adaptive local processors, HPA with stable per-pod width, or an explicitly bounded two-level controller with different update periods. Never allow two independent writers to scale the same dimension.

Proposed first estimator per queue for an eligible ready backlog B, arrivals λ jobs/s, observed successful service time S seconds/job, clearance target D seconds, utilization target u and per-pod worker width W:

```text
desired_slots = ceil((λ + B / D) * S / u)
safe_slots = min(desired_slots, tenant_cap, global_cap, memory_cap, pool_cap)
desired_pods = clamp(ceil(safe_slots / W), min_replicas, max_replicas)
```

All denominators must be positive. Unset caps are unbounded, explicit zero can mean an operator pause depending on the existing API. Account for rate budgets as throughput constraints and surface infeasible deadlines. Feed measured queue eligibility and ready age, excluding future and blocked jobs. Use a robust service estimator and compare with a fixed baseline. Do not count shared queue gauges once per replica. Never sum percentiles. Use weighted histograms or raw samples.

Shadow first. Example starting bounds are 15-second observations, 2 fresh windows before upscaling, at most 2× per minute, 5-minute scale-down stabilization and no scale-in on stale data. Check against observed pod startup time. Simulate 1×, 10×, 1×, pause, unavailable metric and downstream rate saturation. Hold or drain safely during rollouts. Record queue SLO breaches, throughput, replica seconds, memory, active claims and adjustment count.


# K053 · Normalize queue telemetry and age

P1 · target 8.3 · Autoscaling · effort high

Prerequisites — K003, K008

Local implementation. Use a disposable test environment.

## Scope

Define ready depth, oldest ready age, deferred work, arrival and completion deltas, service percentiles, available global slots and pool pressure. Trace where identical shared queue values are emitted on multiple nodes.

## Read these existing files first

- `lib/kiqside/monitoring/metrics.ex`
- `lib/kiqside/monitoring/insights.ex`
- `test/ready_time_test.exs`
- `deploy/kiqside/templates/hpa.yaml`

## Acceptance

A delayed job cannot inflate ready age. Verify time units, counter reset, duplicate scraping and missing values. Provide queries that deduplicate shared gauges while summing local counters.

## Safety and rollback

Use bounded labels. Report unknown explicitly instead of replacing stale measurements with zero.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K053`.


# K054 · Build a deterministic sizing controller

P1 · target 8.3 · Autoscaling · effort xhigh

Prerequisites — K053

Local implementation. Use a disposable test environment.

## Scope

Implement a pure recommendation function based on arrivals, backlog clearance deadline, measured service time and target utilization. Clamp by memory, DB pool, tenant, global rate budgets and physical maxima. Add shadow mode and explanation codes.

## Read these existing files first

- `lib/kiqside/monitoring/policy.ex`
- `lib/kiqside/runtime.ex`
- `test/policy_v6_test.exs`

## Acceptance

Replay flat, step, noisy, saturated and idle traces. Test zero service, expired measurements and unknown nodes. Check bounded step changes, scale-up latency, cooldown and min floor.

## Safety and rollback

No live capacity writes in shadow mode. Retain current settings when samples are stale.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K054`.


# K055 · Coordinate local scaling and shared permits

P1 · target 8.3 · Autoscaling · effort xhigh

Prerequisites — K054, K050

Local implementation. Use a disposable test environment.

## Scope

Separate processor adjustment from replica scaling. Assign a single writer per control variable, apply cooldown and drain before shrinking. Include remote session credits, tenant limits and store pressure in capacity accounting.

## Read these existing files first

- `lib/kiqside/monitoring/policy.ex`
- `lib/kiqside/cluster_control.ex`
- `lib/kiqside/supervisor.ex`
- `lib/kiqside/execution/batch.ex`

## Acceptance

Simulate partition and rejoin, simultaneous node adjustments and a manual override. Verify no oscillatory changes under steady load, cap compliance and no killed active jobs.

## Safety and rollback

On telemetry failure keep safe capacity and freeze downscaling. Manual override wins with documented expiry.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K055`.


# K056 · Harden existing Helm HPA paths

P1 · target 8.3 · Autoscaling · effort high

Prerequisites — K054

Local implementation. Use a disposable test environment.

## Scope

Extend the existing HPA chart with optional external recommendation metrics, explicit controller modes, tenant selectors and stabilization. Document a Prometheus adapter mapping and handling for per-pod versus shared metrics.

## Read these existing files first

- `deploy/kiqside/templates/hpa.yaml`
- `deploy/kiqside/values.yaml`
- `scripts/check-scaling.sh`
- `deploy/kiqside/templates/worker.yaml`

## Acceptance

Render CPU-only, age, depth and recommendation variants. Reject two replica owners, invalid bounds and absent selectors. Verify readiness, disruption budget and termination grace.

## Safety and rollback

Do not deploy on chart render. Reverting to fixed replicas must preserve running work.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K056`.


# K057 · Add repeatable load and cost replay

P1 · target 8.3 · Autoscaling · effort high

Prerequisites — K055, K056

Local implementation. Use a disposable test environment.

## Scope

Build a deterministic load trace and compare fixed replicas, current adaptive policy and proposed control. Record queue latency, oldest age, throttle duration, replica seconds and changes per hour.

## Read these existing files first

- `bench/pressure.sh`
- `bench/concurrency.sh`
- `deploy/monitoring/grafana.json`
- `deploy/monitoring/alerts.yml`

## Acceptance

Include a rate-limited downstream service and a missing metric. Verify extra replicas cannot bypass configured limits. Add a panel showing which clamp dominated and when.

## Safety and rollback

Counts of requested replicas alone cannot support cost savings. Report actual resource consumption and SLO breaches.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K057`.


# K058 · Validate scale-out and scale-in on Kubernetes

P1 · target 8.3 · Autoscaling · effort xhigh

Prerequisites — K057, K052

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

Run the isolated staging drill with the actual external metrics adapter. Step the load, drain it, remove a metric, restart a worker pod and roll back to the prior policy.

## Read these existing files first

- `scripts/check-scaling.sh`
- `scripts/kubernetes.sh`
- `deploy/kiqside/templates/disruption.yaml`

## Acceptance

Capture event timeline, recommendation vs actual replicas, p95 ready age and CPU seconds at equal completed work. Verify capacity returns to target floor and no tenant starvation.

## Safety and rollback

Abort on namespace mismatch, runaway replicas or unexpected shared resources. Preserve events and remove only labeled fixtures.

## Evidence

Give input traces, control decisions, clamp reasons and resource totals. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/07-scaling.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K058`.


# 08 · Workflow reliability

Kiqside.Flow already has preview, simulation, signals, approvals, append and downstream replay. Workflow and Saga already handle dependency ordering and sequential compensation. Extend compatible paths and preserve experimental flags. Do not rebuild the existing editor.

- Version each normalized plan. Track step IDs separately from logical names and execution attempts. Compare unresolved, skipped, cancelled and dead branches. A simulation has no side effects and must admit uncertainty for missing results, deadlines and external signals.
- A replay creates a new execution linked to the source. Preserve the original immutable audit history. Check retention on upstream results at preview and at submit. Require an explicit decision for chargeable jobs, expired approvals and partial compensation.
- Compensate only completed steps in reverse topological order. A dependent undo must succeed before an earlier prerequisite undo. Use an idempotent operation key per reverse action. Leave a failed compensation visible as needs intervention. Never infer reversal of an already performed external payment.
- Validate with a diamond graph plus an unrelated branch, a paused approval, two simultaneous operators, failed compensation, expired result and a version update between preview and execute. Keep screenshots and incident summaries free of arguments and customer identifiers.


# K059 · Make workflow planning reproducible

P1 · target 8.4 · Workflow operations · effort high

Prerequisites — K006, K008

Local implementation. Use a disposable test environment.

## Scope

Extend preview and simulate with a versioned export of graph, conditions, known and unknown outcomes, unresolved approvals and affected descendants. Introduce a deterministic input fingerprint and sanitized diff.

## Read these existing files first

- `lib/kiqside/flow.ex`
- `lib/kiqside/template.ex`
- `kiqside_web/lib/editor.ex`
- `test/plan_test.exs`

## Acceptance

The same version and fixture outcomes produce identical plans. Missing results stay unknown. Compare simulation with real executions for matched success, dead and cancellation paths.

## Safety and rollback

Run no workers during preview. Do not include encoded secrets in portable plans.

## Evidence

Attach a redacted before-and-after plan, event history and duplicate-effect checks where applicable. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/08-workflows.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K059`.


# K060 · Make partial replay auditable and safe

P1 · target 8.4 · Workflow operations · effort xhigh

Prerequisites — K059, K005

Local implementation. Use a disposable test environment.

## Scope

Before replay compute retained parent dependencies, external effects, approvals and version conflicts. Require an explicit replay key plus expected definition version. Audit original and fork IDs and redacted scope.

## Read these existing files first

- `lib/kiqside/flow.ex`
- `kiqside_web/lib/workflow_actions.ex`
- `test/workflow_test.exs`
- `lib/kiqside/result.ex`

## Acceptance

Two operators repeating a key create one fork. Expired required results block replay. A successful unrelated branch cannot rerun. Confirm previous history remains immutable.

## Safety and rollback

Keep normal retries distinct from operator replay. No implicit re-execution of compensated or chargeable steps.

## Evidence

Attach a redacted before-and-after plan, event history and duplicate-effect checks where applicable. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/08-workflows.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K060`.


# K061 · Extend compensation and durable approvals

P1 · target 8.4 · Workflow operations · effort xhigh

Prerequisites — K060

Local implementation. Use a disposable test environment.

## Scope

Add a versioned opt-in compensation plan for fan-out and joins. Save completion order and reverse dependencies. Bind approvals to step generation and actor with an explicit deadline and resumable repair cursor.

## Read these existing files first

- `lib/kiqside/saga.ex`
- `lib/kiqside/checkpoint.ex`
- `lib/kiqside/flow.ex`
- `test/flow_test.exs`

## Acceptance

Exercise one failed branch, concurrent approval and cancellation, duplicate signals and a crash in compensation. Each eligible completed step is reversed in safe dependency order or awaits intervention.

## Safety and rollback

Never imply rollback of arbitrary side effects. Keep legacy sequential Saga inputs valid.

## Evidence

Attach a redacted before-and-after plan, event history and duplicate-effect checks where applicable. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/08-workflows.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K061`.


# K062 · Expose a workflow incident view

P1 · target 8.4 · Workflow operations · effort high

Prerequisites — K060, K009

Local implementation. Use a disposable test environment.

## Scope

Extend LiveView with a safe replay preview, dependency diff, blocked reason, attempt timeline and a copyable scrubbed incident summary. Include revision conflict, missing parents and operator role states.

## Read these existing files first

- `kiqside_web/lib/pages/workflow.ex`
- `kiqside_web/lib/pages/dependencies.ex`
- `kiqside_web/lib/workflow_actions.ex`
- `scripts/browser/dashboard.cjs`

## Acceptance

Check keyboard navigation and small screens in all supported locales. A read-only role may inspect a sanitized graph but cannot approve or launch. Verify drill-down under a large DAG.

## Safety and rollback

Avoid loading unbounded histories or exposing raw secrets. Existing workflow URLs must remain valid.

## Evidence

Attach a redacted before-and-after plan, event history and duplicate-effect checks where applicable. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/08-workflows.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K062`.


# K063 · Qualify additive minor releases

P1 · target 8.4 · Workflow operations · effort high

Prerequisites — K061, K062, K045, K051, K057

Local implementation. Use a disposable test environment.

## Scope

Define reader-first deployment and compatibility windows for remote queues, catalog generations, scaling and workflow changes. Assemble a per-minor migration matrix and local consumer fixtures for pre-feature clients.

## Read these existing files first

- `UPGRADING.md`
- `.github/workflows/release.yml`
- `mix.exs`
- `CHANGELOG.md`

## Acceptance

Run old writer with new reader, new writer with disabled feature, rollback after drain and plugin compatibility. Include contract tests for worker loss during an approved workflow.

## Safety and rollback

Version labels are planning targets. Apply K024–K032 checks anew to each proposed stable source. Lab results are tracked independently.

## Evidence

Attach a redacted before-and-after plan, event history and duplicate-effect checks where applicable. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/08-workflows.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K063`.


# 09 · Multi-region and disaster recovery

Deliver a staged active/passive reference topology for a tenant. Different tenants may have different home regions. Simultaneous writes for the same tenant in multiple regions are outside the initial guarantee. Retain the existing single-region default. Implement a local authority simulator first. Production qualification needs independent failure domains, a reviewed quorum-backed authority, support for enforceable old-writer fencing and actual drills.

| Stage | Entry condition | Refusal behavior |
|---|---|---|
| Prepare | Known ownership generation and inventory of all producers, cron, outbox and remote sessions | Unknown path holds promotion |
| Freeze | Admission disabled and pending external effects listed | Stop adding work |
| Fence | Previous writer demonstrably isolated at infrastructure level, expired grants and old connections invalidated | No new authority |
| Verify | Destination schema, restore and replay position within approved loss budget | Keep destination isolated |
| Promote | Higher durable epoch and destination-only write controls | Freeze on ambiguous grant |
| Reconcile | Verify canary, stale ACK rejection, missing IDs, workflow cursors and effects | Quarantine uncertain effects |
| Resume | Operators confirm staged traffic and agreed SLO | Hold or transition to a higher epoch |

Every write path must obey the fence at the authoritative transition. A route-cache check or a row stored only on two independent primaries is insufficient. Require a tested way to isolate previous primaries even during partition. A restored primary may carry stale epochs. Never reset the external authority from its backup. Use controlled failback with a new monotonically increasing grant.

Proposed rehearsal targets for planned cuts are zero missing acknowledged jobs and verified service within five minutes. For unplanned loss, start with recovery within fifteen minutes and at most one minute of measured data exposure on an explicitly accepted asynchronous profile. These are hypotheses. For workloads demanding zero loss, fail closed where synchronous durability cannot be demonstrated. Report actual loss count, time window, oldest queued age, business effect reconciliation, queue restoration time and backlog catch-up separately. A successful canary alone is insufficient.

Use specs/dr-cases.csv for independent drills. Keep snapshot backups immutable in the lab. Store manifests without secrets. Stop and isolate on any sign of dual writes, cross-tenant delivery or uncertain ownership. Pause automatic replay until a reviewer resolves ambiguous effects.


# K064 · Define regional safety boundaries

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K047, K005, K014

Local implementation. Use a disposable test environment.

## Scope

Write a failure model for per-tenant home regions, acknowledged writes, ambiguous writes, stale consumers and side effects. Specify a single writer per tenant, a monotonic epoch from an authoritative quorum service and explicit dependencies.

## Read these existing files first

- `ARCHITECTURE.md`
- `lib/kiqside/storage/cluster.ex`
- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/cluster_control.ex`

## Acceptance

Model regional partitions, minority isolation, lagging replica, lost clock sync and restore from snapshot. State RPO and RTO as per-profile targets with no implicit zero data loss.

## Safety and rollback

A Redis counter or restored database cannot alone establish globally monotonic authority. Default to no promotion without proven fencing.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K064`.


# K065 · Implement an executable ownership model

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K064

Local implementation. Use a disposable test environment.

## Scope

Create a small deterministic state explorer for grant, renew, enqueue, claim, finish, revoke, isolate, replication lag, promote and restore. Track current authority separately from copied queue data.

## Read these existing files first

- `test/property_test.exs`
- `test/reservations_test.exs`
- `bench/handoff.exs`

## Acceptance

Enumerate bounded traces and seeded longer runs. Demonstrate a failing counterexample with fencing intentionally disabled in the test model and no dual accepted writer with fencing enabled.

## Safety and rollback

Document model bounds and unmodeled failure modes. No assumption of instantaneous invalidation during a partition.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K065`.


# K066 · Introduce a fenced routing interface

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K065, K049

Local implementation. Use a disposable test environment.

## Scope

Create a region authority behaviour and lab implementation with compare-and-swap epochs, lease expiry, refusal on uncertainty and assignment history. Resolve tenant to home region and require a valid write grant on every mutating path.

## Read these existing files first

- `lib/kiqside/tenant.ex`
- `lib/kiqside/runtime.ex`
- `lib/kiqside/client.ex`
- `lib/kiqside/storage.ex`

## Acceptance

Simulate concurrent promotions, stale router cache and expired grant during a request. A stale caller cannot enqueue, retry, alter schedules or finish. Read-only inspection identifies freshness.

## Safety and rollback

Infrastructure must enforce old-writer isolation. A preflight lookup alone cannot close the check-to-write race.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K066`.


# K067 · Fence PostgreSQL transitions and promotion

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K066

Local implementation. Use a disposable test environment.

## Scope

Implement an approved single-writer PostgreSQL topology with a durable epoch guard inside state-changing transactions, external old-primary fencing and a replay-position barrier. Include in-flight outbox rows and ledger cuts.

## Read these existing files first

- `lib/kiqside/storage/postgres.ex`
- `lib/kiqside/storage/schema.ex`
- `bench/postgres_failover.sh`
- `bench/replica_lag.sh`

## Acceptance

Rehearse isolated primary, denied old writes, pending transactions, lag beyond budget, promotion refusal and catch-up. Prove newly admitted work survives the planned switchover.

## Safety and rollback

Do not auto-promote on health failure alone. Require authoritative infrastructure fencing and measured replication position.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K067`.


# K068 · Constrain Redis regional recovery

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K066

Local implementation. Use a disposable test environment.

## Scope

Map every mutation including bulk claims, cron, retry, metadata and finish to tenant-local epoch guards. Combine store isolation with an independent authority and replica watermark check. Default to manual cold restore when proof is absent.

## Read these existing files first

- `priv/lua/reserve.lua`
- `priv/lua/finish.lua`
- `priv/lua/replay.lua`
- `lib/kiqside/storage/cluster.ex`
- `scripts/sentinel-drill.sh`

## Acceptance

Exercise stale token after replica promotion, same-slot script keys, restored old counter and paused producer. Verify unsupported topologies reject writes during failover.

## Safety and rollback

Redis asynchronous replication can lose acknowledged writes. Never advertise zero loss for this profile.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K068`.


# K069 · Reconcile effects and remote receipts

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K067, K068, K038

Local implementation. Use a disposable test environment.

## Scope

Add a dry-run reconciliation tool keyed by stable business ID and source generation. Classify completed, definitely pending, duplicate receipt, uncertain effect, missing dependency and diverging result. Version each decision.

## Read these existing files first

- `lib/kiqside/outbox.ex`
- `lib/kiqside/execution/idempotency.ex`
- `lib/kiqside/result.ex`
- `lib/kiqside/flow.ex`

## Acceptance

Restore intentionally lagged fixture data and delayed remote finishes. Produce the same reconciliation plan twice. A missing provider receipt stays held until reviewed.

## Safety and rollback

No blind replay of payments, notifications or partially compensated workflows. Store only redacted evidence.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K069`.


# K070 · Build region-aware backup and restore verification

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K069, K061

Local implementation. Use a disposable test environment.

## Scope

Create manifests with backend, schema, epoch, cutoff, replication position, object digest, retention and key reference. Restore to a quarantined target with writers, retries, cron, remote pollers and publishers disabled.

## Read these existing files first

- `scripts/backup.sh`
- `scripts/restore.sh`
- `scripts/backup-check.sh`
- `scripts/daily-backup.sh`

## Acceptance

Reject incomplete, inconsistent and wrong-generation snapshots. Validate reachable results, job counts, deferred timers, workflow inputs and audit continuity before admission.

## Safety and rollback

No secrets in the manifest. Never attach a restored instance to production endpoints during validation.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K070`.


# K071 · Implement planned switchover and failback

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K070, K055

Local implementation. Use a disposable test environment.

## Scope

Implement a resumable operator plan with precheck, freeze, drain, final position, isolate source, validate destination, issue higher epoch, canary, reconcile and ramp. Reuse the process for failback with another higher epoch.

## Read these existing files first

- `lib/kiqside/cluster_control.ex`
- `bench/handoff.exs`
- `scripts/restore.sh`
- `lib/kiqside/runtime.ex`

## Acceptance

Interrupt and resume each phase. Downgrade attempts, insufficient evidence or loss of quorum keep writes disabled. Confirm the old region cannot resume stale tasks.

## Safety and rollback

Before promotion abort only with proven single ownership. After promotion use a new transition, never toggle a stale primary back on.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K071`.


# K072 · Expose a read-only regional operations view

P2 · target 9.0 · Regional recovery · effort high

Prerequisites — K071, K051, K062

Local implementation. Use a disposable test environment.

## Scope

Show tenant home, authority age, applied position, last verified restore, RPO estimate, in-flight uncertainty and recovery phase. Add a role-scoped dry-run plan export linked to incident IDs.

## Read these existing files first

- `kiqside_web/lib/pages/infrastructure.ex`
- `lib/kiqside/monitoring/alerts.ex`
- `deploy/monitoring/grafana.json`
- `deploy/monitoring/alerts.yml`

## Acceptance

Test missing data, stale metrics, ongoing switchover, split connectivity and clock skew. Show unknown freshness explicitly. Confirm a dashboard click cannot promote a region.

## Safety and rollback

Keep control actions separate from the dashboard. Bound label cardinality and redact tenant identifiers.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K072`.


# K073 · Run two-region disaster recovery game days

P2 · target 9.0 · Regional recovery · effort xhigh

Prerequisites — K071, K072, K058

Operator lab only. Without an authorized isolated runner, provide prerequisites and a drill plan only.

## Scope

In approved isolated environments with independent failure domains and separate authority, test planned migration, sudden primary loss, isolated old primary, replication lag, authority outage and controlled return. Repeat each supported profile three times.

## Read these existing files first

- `bench/live_handoff.sh`
- `bench/postgres_failover.sh`
- `bench/sentinel.sh`
- `OPERATIONS.md`

## Acceptance

Time from loss to verified canary and recovered service. Measure acknowledged IDs missing, duplicate effects, held IDs, refused stale writes and reconciliation duration. Report worst case and aborted exercises.

## Safety and rollback

Stop at any simultaneous acceptance. Preserve evidence, isolate both writers and require manual reconciliation. Lab observations are profile-specific.

## Evidence

Report authority generations, failed transitions, recovery measures and unresolved effects. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/09-regions.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K073`.


# 10 · Decision record

Use one record per workload, revision and supported topology. Score four independent dimensions. An unrelated feature cannot compensate for incorrect execution.

| Dimension | Passing evidence | Disqualifier |
|---|---|---|
| Correctness | Full ID reconciliation, stale token rejection, correct rollback, tenant isolation and no observed duplicate committed effects | Any unexplained missing ID, unsafe mutation or unauthorized cross-tenant read |
| Operations | Repeatable recovery exercises and bounded resources, complete rollback with realistic clients | Failed recovery, unknown scope, incomplete release evidence |
| Performance | Matched paired samples with declared thresholds and scope, including raw resource traces | Unmatched stores, versions, producer shape, persistence or completion |
| Adoption | Fresh client installation, examples, migration, documented costs and reproducible failure recovery | Unsupported claim, unverifiable license comparison or missing user path |

Candidate differentiators to verify are four server-side worker runtimes, tenant lifecycle without restart, auditable selective replay, transparent scaling recommendations and tested regional recovery. Establish current Oban OSS, Web and Pro capabilities from public documentation at test time. Evaluate Pro global and rate limits, queue partitioning, workflows, approval signals, compensation, recovery and public operational tooling in their best supported configurations. Include total cost of the extra stores, operator time and support. Web is open source.

Issue a separate release decision and comparison decision. A release may pass with an unverified competitor comparison. Unsupported profiles are not wins. Report outcomes as verified advantage for a named scenario, parity, regression, inconclusive or unavailable. Never label the whole product faster based on one benchmark. Retain signed-off references and rerun on a new commit for material changes.


# K074 · Package operator and adopter journeys

P2 · target 9.0 · Decision · effort high

Prerequisites — K063, K072

Local implementation. Use a disposable test environment.

## Scope

Create runnable examples for a Rails producer plus Go worker, Ecto transaction plus Elixir workflow, tenant onboarding and controlled region rehearsal. Document the minimum standalone deployment and optional infrastructure separately.

## Read these existing files first

- `README.md`
- `MIGRATION.md`
- `examples/phoenix.exs`
- `sdk/README.md`

## Acceptance

Fresh operators reproduce each supported path using synthetic data, test breakage and follow rollback without author context. Verify examples against real public API and schema versions.

## Safety and rollback

Mark experimental features and unavailable regional profiles clearly. No copied proprietary examples or external credentials.

## Evidence

Separate measured results, design targets, unsupported comparisons and the exact rollout decision. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/10-decision.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K074`.


# K075 · Assess release readiness with independent evidence

P2 · target 9.0 · Decision · effort xhigh

Prerequisites — K074, K052, K058, K073, K032

Review checkpoint. Prepare the decision record and report any missing human evidence.

## Scope

Consolidate release-family decisions, migration cutoffs, active risks, DR limits, support tiers and downstream client matrix. Re-run the release process for the actual target SHA independently of 8.0 evidence. Collect a human verification of each assertion.

## Read these existing files first

- `ROADMAP.md`
- `UPGRADING.md`
- `.github/workflows/release.yml`

## Acceptance

Every stable candidate must have its own evidence, including four matching endurance reports, fresh installs and tested rollback. Record go, hold or reduce scope by profile. Resolve unresolved incident risks first.

## Safety and rollback

No automatic publish, no inheritance of an earlier stable decision. A blocked Pro comparison never counts against OSS correctness.

## Evidence

Separate measured results, design targets, unsupported comparisons and the exact rollout decision. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/10-decision.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K075`.


# K076 · Decide which comparisons are defensible

P2 · target 9.0 · Decision · effort xhigh

Prerequisites — K075, K022

Licensed benchmark only. Require an authorized real Pro installation and approved lab before collecting any results.

## Scope

Repeat licensed paired trials on the final assessed source and current pinned competitor. Apply the frozen decision rules per scenario. Include distinct functionality, operational effort, cost assumptions and a complete limitations section.

## Read these existing files first

- `BENCHMARKS.md`
- `README.md`
- `bench/comparison/run.sh`

## Acceptance

Tie every proposed claim to an accessible report reference, version, hardware, sample size, intervals and correctness gate. Include inconclusive outcomes and regressions. Verify disclosure permissions.

## Safety and rollback

If evidence is missing or publication is restricted, keep the comparison private or explicitly unverified. Never claim universal superiority.

## Evidence

Separate measured results, design targets, unsupported comparisons and the exact rollout decision. Report a blocked or partial result if live evidence is missing. Include a concise handoff per RULES.md. If opened as a single file, also load docs/10-decision.md and RULES.md from this pack or obtain the complete brief via `python3 kiq.py prompt K076`.
