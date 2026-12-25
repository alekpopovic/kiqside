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

For tenant switching use an exported `allowed?(socket, action, tenant)` callback. The action is one of `"tenant"`, `"pause"`, `"resume"`, `"scale"`, `"retry"` or `"cancel"`. Return true only for permitted combinations. The default namespace uses `nil`. The host must authorize reads of the default namespace before mounting the dashboard. A legacy one-argument callback cannot enable tenant switching.

Set `socket.assigns.audit_actor` to an opaque string identifying the operator. Mutation results go to the tenant’s bounded Redis audit list on a best-effort basis. Exported files contain the matching history sample. The active view samples a single Redis scan page. Scaling affects the local node.
