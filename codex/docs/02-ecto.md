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
