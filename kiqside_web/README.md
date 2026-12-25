# Kiqside Web

Optional read-only LiveView dashboard for Kiqside. Add the package to a Phoenix
application with LiveView 1.1 and mount it inside an authenticated admin
`live_session` with an authorization hook.

```elixir
live "/jobs", Kiqside.Web
```

Use a scope without a module alias. Authorization belongs to the host application.
For local development use the sibling Kiqside checkout and run `mix test` here.
