# Kiqside Web

Optional LiveView dashboard for Kiqside. Add the package to a Phoenix
application with LiveView 1.1 and mount it inside an authenticated admin
`live_session` with an authorization hook.

```elixir
live "/jobs", Kiqside.Web
```

Use a scope without a module alias. Authorization belongs to the host application.
For local development use the sibling Kiqside checkout and run `mix test --no-start` here.

Mutations are disabled by default. Set `config :kiqside_web, authorize: {MyApp.Admin, :allowed?}`
to a function that verifies the current LiveView socket on every action and returns true
only for administrators. Authenticate reads using the host live_session. Search covers
the last 1,000 outcomes. Submit an ID to inspect a pending job without arguments.

For tenant switching use an exported `allowed?(socket, action, tenant)` callback. The action is one of `"tenant"`, `"pause"`, `"resume"`, `"scale"`, `"retry"` or `"cancel"`. Return true only for permitted combinations. The default namespace uses `nil`. The host must authorize reads of the default namespace before mounting the dashboard. The one-argument callback only grants pause, resume, retry, cancel and scale. Explicitly grant any additional actions through the three-argument callback. These are `rate`, `cron_on`, `cron_off`, `drain`, `restart`, `outbox` for inspection and `outbox_retry` for failed rows. Grant `move` for ready-job transfers and `workflow` for the editor, timeline and approvals. Limit the editor to trusted worker modules with `config :kiqside_web, editor_workers: [MyApp.Worker]`. Configure `:outbox_repo` on Kiqside for outbox access.

Set `socket.assigns.audit_actor` to an opaque string identifying the operator. Mutation results go to the tenant’s bounded audit history on a best-effort basis. Exported files contain the matching history sample. The active view samples a single Redis scan page or up to 100 records on ETS and PostgreSQL. Grant `create_queue` separately for runtime queue creation. The `scale` action sets a target per worker node in the tenant. Check the total across replicas before increasing it.

Filter outcomes with `min_us:` and `category:`. Select ready jobs to move them in bulk or drag a job to the front of a queue. Review dependency stages and success, failure or completion conditions before submitting a workflow. Use the timeline to pause, resume or approve work.

## Dashboard navigation and assets

Use the existing LiveView route. Append `?view=overview`, `?view=queues`,
`?view=history`, `?view=workflows`, `?view=analytics` or `?view=nodes` to
bookmark a page. Live patches retain the current draft and filters in memory.
An ordinary reload resets filters. The supplied host keeps the last draft per
actor and tenant in PostgreSQL for an hour, including job arguments. Keep sensitive data out of drafts. Embedded installations without a draft adapter use private ETS until expiry or restart. Avoid concurrent edits to the same draft across tabs.
Retries of an unchanged draft reuse its submission key. Confirm the previous
result before editing a draft after an uncertain submission.

The host supervises `Kiqside.Web.Feed` after Phoenix PubSub. Set
`config :kiqside_web, pubsub: MyApp.PubSub` and add
`{Kiqside.Web.Feed, MyApp.PubSub}` to use one local two-second refresh
cycle with tenant-specific samples. Standalone mounts retain timer refresh.
Use Ctrl+K to search the current job sample or look up an exact pending ID.
Additional routes use `jobs`, `failed`, `scheduled`, `logs`, `workers`, `alerts`,
`settings`, `cron`, `audit` and `users`. Inventory pages sample up to 100 rows.
The time filter operates on the retained history sample. Users requires a
host account adapter, the default namespace and the accounts permission.

The package embeds precompiled Tailwind CSS scoped to `#ks`. To edit styles,
run `npm ci && npm run build` in `kiqside_web/assets` and commit the generated
`priv/dashboard.css`. Rebuild after adding utility classes in templates.

## Standalone host controls

Follow `?view=queues&queue=default` to inspect a queue or `?view=analytics&queue=default` to export its activity. The host flushes counts every five seconds and retains up to 90 days in PostgreSQL. Charts use UTC and include worker observations since deployment. Empty intervals can represent missing data. Recent history and drain estimates still use the bounded event sample.

Press Ctrl+K or Command+K for page shortcuts and history filters. Settings stores visible metrics and the leading metric per account and tenant on the current browser. Add the dashboard to the home screen using the web manifest. An online connection is required.

Export a version 1 workflow definition from the editor. Convert between JSON and YAML with `python3 scripts/workflow.py yaml < flow.json > flow.yaml` or `python3 scripts/workflow.py json < flow.yaml > flow.json` from the repository root with PyYAML installed. Review arguments before saving or sharing files. The editor validates worker names against the host allowlist.

## Dashboard languages

Choose English, Srpski or Hrvatski in Settings. The LiveView renders localized navigation, controls, chart labels, confirmations and accessible names. The browser remembers the selection. Queue names, IDs, event payloads and submitted action values stay unchanged. The Compose host also remembers this language on the sign-in page. Technical codes and some runtime messages remain in English.

## Workflow canvas

Load the [Designer hook](https://github.com/alekpopovic/kiqside/blob/main/deploy/host/priv/static/designer.js) before creating the LiveSocket and merge `Designer` into its hooks. See the [host connection](https://github.com/alekpopovic/kiqside/blob/main/deploy/host/priv/static/connect.js) for registration. Keep the form controls available for keyboard navigation.
