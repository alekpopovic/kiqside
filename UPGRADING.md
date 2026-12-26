# Upgrading to Kiqside 8

## From 8.0.0-rc.4

Back up storage and update workers and web together. Dead job retries now honor the outstanding quota. Handle `{:error, :overloaded}` by waiting for capacity. Automatic replay remains eligible after a quota rejection. Review administrator access before allowing operators to reveal job arguments or results. The host audits each reveal.

## From 8.0.0-rc.3

Back up the databases and update workers and web replicas together. Allow the host to create passkey and activity reporting tables. Existing activity without a worker heartbeat has incomplete coverage. Compare queue wait after rollout against a new baseline because scheduled and retry delays no longer count as ready time.

Keep the existing SECRET_KEY_BASE. Passkeys require an explicit origin and key rotation requires a configured timer and consumer reload. Read the [Compose guide](https://github.com/alekpopovic/kiqside/blob/main/deploy/COMPOSE.md) before enabling either. Test limits with a nonproduction tenant before setting quotas on an existing backlog.

## From 8.0.0-rc.2

Back up the databases, then update the host, workers and dashboard together. The supplied host creates PostgreSQL tables for activity and login attempts and adds recovery code storage on startup. Keep SECRET_KEY_BASE stable. Existing single-use codes remain usable until consumed or replaced. Verify direct peer allowlists before restarting behind a proxy.

Activity starts at deployment. A crash can lose unflushed observations. Exported charts are operational indicators and cannot reconstruct historical jobs. Queue scheduling and category policies are opt-in. A retry or snooze at or beyond a job deadline now enters the dead queue immediately with category `workflow_timeout`. Review dead-letter automation before rollout.

## From 8.0.0-rc.1

Upgrade all worker nodes before issuing new pause and cancel commands. New workers honor legacy pause entries, but old workers cannot read individual controls. Drain or reconcile pending cancellations before rolling back. Automatic replay uses a new internal dead-page operation. Custom backends that enable this feature must implement `metadata({:dead_page, anchor})` and return up to 101 raw entries starting at the anchor, or an empty list if it disappeared. Per-job resume requires `metadata({:delete, key})`.

Keep a persistent SECRET_KEY_BASE across web replicas and restarts. New drafts are encrypted. Legacy drafts remain readable until expiry. Rotating the key makes existing encrypted drafts and managed factors unreadable. The host adds a nullable recovery digest column. Re-enrolling a managed factor replaces any existing recovery code.

## From version 7

Back up PostgreSQL and Redis and verify a restore first. Deploy matching core, host and dashboard versions. The example host creates a drafts table and adds nullable factor and expiry columns on boot. Existing keys stay valid until rotated. Test with a stable SECRET_KEY_BASE before enrolling managed MFA. Keep that key for future deployments. Stop older web replicas before using the new controls, as they cannot enforce factor or expiry settings.

Verify the new memory limits against actual store usage before recreating services. Set KIQSIDE_REDIS_MEMORY and KIQSIDE_POSTGRES_MEMORY to suitable values. No queue payload migration is needed. Custom storage adapters exposing dashboard inventories need inventory(kind, offset) returning up to 100 raw rows.

The shared dashboard feed now runs loads in separate processes. Do not rely on caller process state other than the bound tenant. Pending drafts from an older ETS-only deployment do not migrate. New host drafts expire after an hour.

Version 8 is a release candidate. Use the same Git revision for the core
and dashboard. The MIT license covers both packages. Public functions in
Kiqside, Worker and Flow are the application interface. Treat storage keys,
Lua scripts, internal modules and the example host API as implementation
details. Pin a revision and test custom storage implementations before rollout.

## From version 6

1. Back up the stores and verify a restore. Drain old workers and deploy
   matching web and worker packages. The host adds PostgreSQL tables for
   sessions, limits, managed accounts and API keys during bootstrap.
2. Keep OIDC, automatic replay and outbound job events disabled until
   the corresponding identity, idempotency and delivery policies are tested.
   The browser session cookie uses SameSite Lax for top-level OIDC redirects.
   Plan a fresh login. Reserve the `oidc:` prefix for external subjects.
3. Review the new `audit`, `accounts` and `cron_write` permissions.
   Keep the default namespace behind authenticated read access.
   Runtime cron is limited to modules explicitly listed in `cron_workers`.
4. Verify each worker target in Prometheus. The host adds a tenant label
   to samples. Update dashboards and avoid aggregating replicated store
   counters more than once.
5. To roll back, stop publishers and drain workers. Disable runtime schedules
   and redrive policies before starting the earlier release. Managed users
   and keys require the new host. Reconcile external effects before restoring.

## From version 5

1. Back up both stores and rehearse the switch on isolated volumes. Drain old workers before changing their scheduling policy. Keep tenant names, queue names and storage settings unchanged.
2. Check numeric priority mappings and the default `fair_every: 20` rotation. Checkpoint data is removed on acknowledgement. Persist any required business record separately before returning success.
3. Build the matching web and worker services together. Move the browser entry point to `/login`. Update custom authorization callbacks for `create_queue` and review `scale` permissions. Dashboard targets now apply per worker node across the tenant.
4. Check `/health`, submit a probe, check its result and compare queue counts before reopening traffic. For rollback, drain again and restore the matching software and configuration. Reconcile writes before restoring any older snapshot.

## From version 4

1. Restore a backup into an isolated environment. Preserve namespace and tenant
   settings, fences, encryption keys and registered worker names. Finish all ETS
   work before shutdown because the tables are local and volatile. For older
   stores follow the [migration instructions](OPERATIONS.md) first.
2. Stop producers, cron and outbox publishers. Stop version 4 consumers after
   their active leases finish. Older nodes do not enforce the new cluster
   suspension or workflow gates. Avoid mixed writers. Keep pending work in the
   original store. Switching engines does not migrate data.
3. Install both packages. Existing version 4 queues use the same tables and
   Redis namespace. Check the outbox with `Kiqside.Outbox.upgrade(MyApp.Repo)`
   if used. For custom backends test `commit/2` for atomic metadata and job
   changes, `metadata/1` for workflow scans and `move/3` for ready jobs.
   The base storage behaviour alone does not verify those extensions.
4. In each drained tenant compare counts and inspect old workflow IDs.
   `Kiqside.Archiver.reconcile(id)` returns `{:ok, unresolved_ids}` after
   checking the encoded steps. Active leases and expired results can appear
   unresolved. Check external effects and backups before manual recovery.
   The check never requeues a job. Legacy definitions without a submission
   timestamp are skipped by automatic archival until extended.
5. Start one new consumer. Verify a canary result, queue permissions, lease
   recovery and monitoring. Resume traffic gradually. Before rolling back,
   stop writes and reconcile effects since the backup. Version 4 can execute
   gated jobs prematurely. Restore compatible data and binaries together.

## Managed workflows

`Kiqside.Flow.start(steps, request_key)` accepts a 1–256 byte key scoped to
the tenant. Repeat the same key and steps after a lost reply. Changed steps
return `{:error, :request_mismatch}`. A retry returns the initial submission
version. Read `Flow.status/1` for current state. Use live storage to test
these guarantees. Execution is still at least once.

    steps = [
      {"prepare", Prepare, [order_id], []},
      {"send", SendOrder, [order_id], [after: ["prepare"], await: "approve:send"]}
    ]
    {:ok, %{"id" => id}} = Kiqside.Flow.start(steps, "send-order-#{order_id}")
    :ok = Kiqside.Flow.approve(id, "send")

Authorize the caller before approval or `Flow.signal(id, name)`. Signals
are retained for that workflow. Use `Kiqside.Template.parallel/3` for ordered
joins and `expand/4` to append branches with a version check. Use
`Kiqside.Checkpoint.save/1` and `read/0` inside a worker to persist progress.
Make downstream writes idempotent across a crash before the next checkpoint.

`Kiqside.Archiver.archive(id)` compacts a running workflow only when every
step has a retained acknowledgement. It removes encoded steps and event
history. Replay and edits then become unavailable. Search by ID or step name
with `Kiqside.Archiver.search/1`. Set `archive_after` in seconds since the
last submission to opt into minute scans. Schedule compaction before results
expire. Backups, checkpoints and job results have separate lifetimes.
