# Changelog

## 8.0.0-rc.5

* Enforce tenant limits on dead job replay across Redis, PostgreSQL and ETS. Retry automatic admission after capacity returns.
* Batch PostgreSQL claims and completions and reduce Redis commands for independent jobs. Compare throughput, memory and GC across stores and concurrency levels.
* Acknowledge tenant alerts, inspect jobs with audited payload access, customize metrics and edit workflows on a zoomable canvas.
* Explore eight API routes with response examples and five SDKs. Follow the interactive setup guide and compare release measurements.
* Add queue age scaling, a live Redis failover exercise, disk forecasts and an isolated Loki and Tempo check.

This release candidate is for evaluation. Long-duration qualification is pending. Back up storage and deploy web and workers together.

## 8.0.0-rc.4

* Measure ready queue wait from the due time and reset it on replay. Report outstanding tenant work, quota usage and stalled queues.
* Show live workflow dependencies and add bounded undo and redo. Distinguish missing and partial activity from observed zeroes.
* Translate dashboard controls, charts and confirmations into Serbian and Croatian. Add optional managed passkeys and scheduled key rotation.
* Link workflow operations to OpenTelemetry spans. Add Python, Go and TypeScript clients, a searchable plugin catalog and versioned guides.
* Exercise abrupt worker loss and snapshot recovery across independent runners. Prepare checksummed release bundles and validate stable evidence before packaging.

## 8.0.0-rc.3

* Group bulk Redis writes and accelerate dead queue paging on Redis and PostgreSQL. Enforce a four-command budget for the 15,000-job burst.
* Add first-wins coalescing, optional per-category retry limits and age-aware shared pool polling. Stop retries and snoozes that cannot meet a deadline.
* Record hourly host activity by tenant and queue, link queue details to job history and analytics, and add keyboard navigation and layout preferences.
* Import versioned workflow definitions, inspect step outcomes and replay from a selected step. Add CLI diagnostics, export and plugin tooling.
* Support CIDR allowlists, login throttling and multiple single-use recovery codes. Add queue wait alerts and opt-in external backlog scaling.
* Exercise disk and memory pressure, host integration and accessibility. Require matching endurance evidence before stable Hex publication.

## 8.0.0-rc.2

* Continue automatic replay across changing dead queues and isolate cooperative controls by job. Retire associated records on acknowledgement and retention eviction.
* Batch Redis lease checks, history and queue operations. Add weighted polling and version-checked parallel workflow stages with ordered joins.
* Encrypt host drafts, remove deleted accounts' drafts across tenants and support single-use managed MFA recovery, configurable sessions and IP restrictions.
* Explore hourly activity by queue, switch navigation language and opt into desktop alerts for a rising dead count.
* Add disposable PostgreSQL and Sentinel failover drills, rolling Helm updates and optional verified S3 uploads.
* Expand CI through Elixir 1.20 and OTP 29. Add Redis command budgets, local cross-engine samples and longer endurance modes.

## 8.0.0-rc.1

* Page inventories on Redis, PostgreSQL and ETS. Scan beyond the first 100 dead jobs.
* Route ranked groups between priority bands and support cooperative stops, progress, zoned cron and supervised plugins.
* Isolate dashboard reads, persist drafts, manage MFA and key expiry and scope operator actions.
* Add infrastructure alerts, daily restore rehearsals and reproducible queue charts.

## 7.0.0 — development milestone

* Share dashboard reads, manage account sessions and inspect live job inventories. Add workflow simulations and keyed submissions.
* Add grouped priorities, runtime schedules, cooperative pause points, optional dead-letter replay and job webhooks.
* Add replica discovery, autoscaling and backup verification.

## 6.0.0 — development milestone

* Reduce busy processor delays, batch PostgreSQL inserts and collect Redis queue metrics in one call. Rotate priority selection and support runtime queues, shared breakers and worker retry policies.
* Clean up acknowledged checkpoints, retain request receipts and report unresolved workflows. Preview workflows, link children and migrate templates by appending steps.
* Add dashboard accounts, TOTP, scoped API keys, job transfers, workflow controls and browser checks.
* Separate web and worker services. Add optional TLS and monitoring, isolated restores and a Phoenix consumer test.

## 5.0.0 — development milestone

* Commit workflow jobs and definitions together. Add keyed retries, signals, approvals, templates, fenced checkpoints and opt-in archival.
* Coordinate tenant concurrency, worker rate limits and drains. Batch PostgreSQL reservations and acknowledgements, partition ETS and reduce Redis requests.
* Add dashboard workflow editing, queue transfers, latency metrics, HTTPS notifications, import tools and failure tests.
* Provide a Compose host with authenticated LiveView and a probe API, Redis, PostgreSQL, Grafana and Prometheus. See [UPGRADING.md](UPGRADING.md) before switching versions.

## 4.0.0 — development milestone

* PostgreSQL moves from namespace snapshots to indexed tables and concurrent reservations. Follow the offline migration instructions in OPERATIONS.md before starting workers.
* Added indexed ETS queues, portable history, metrics and audit records, Redis batching, admission limits, fair scheduling and optional wakeups.
* Added versioned workflows, branching, pause and replay, longer dependency retention, key rotation and worker failure limits.
* Expanded dashboard controls and permissions, outbox maintenance, Mix commands, tracing, structured logs, deployment examples and local integration checks.
* Job envelopes retain support for legacy reads. Upgrade the core and dashboard together. Review capacity measurements in BENCHMARKS.md.

## 3.0.0 — development milestone

* Added the storage behaviour, ETS and PostgreSQL backends, workflow outputs, deadlines, cancellation, resume and Saga compensation.
* Added bounded payload validation, optional compression and authenticated encryption, fencing, supervised outbox publishing and isolation of failed deliveries.
* Added worker hooks, typed argument checks, Mix commands, batch reservation and acknowledgement APIs, Sentinel support and operational dashboard controls.
* Changed Redis dependency handling and outbox retention. Stop older consumers and upgrade the outbox schema before enabling new publishers. See OPERATIONS.md.

## 2.0.0

Introduced Redis job references, tenant-specific processing, queue controls, operational history and the optional LiveView dashboard.
