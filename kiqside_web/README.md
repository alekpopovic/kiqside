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
the last 200 outcomes. Submit an ID to inspect a pending job without arguments.
