# Migrating a queue to Kiqside

![A submitted job is reserved, executed and acknowledged](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/lifecycle.svg)

## From Oban

Choose a single worker with a stable business identifier. Keep the old worker available for jobs already accepted. Send new work through one producer at a time. If an Ecto change and its job must commit together, add an outbox record to the same transaction.

```elixir
Ecto.Multi.new()
|> Ecto.Multi.update(:invoice, changeset)
|> Kiqside.Outbox.add(:delivery, MyApp.SendInvoice, [invoice_id])
|> MyApp.Repo.transaction()
```

Install the outbox table before switching producers and run a publisher after commit. See the [PostgreSQL example](https://github.com/alekpopovic/kiqside/blob/main/examples/postgres.exs). Revisit retry counts, deadlines and concurrency explicitly. Test rollback of a failed transaction and duplicate delivery of a committed record.

## From Sidekiq

Start an independent namespace. Implement an Elixir worker that accepts the same business identifiers. If the producer is still Ruby, expose a narrow authenticated application endpoint for the operation, validate JSON and enqueue an allowlisted worker. The example host POST /jobs route only enqueues a fixed diagnostic job.

| Existing concept | Kiqside choice | Verify before cutover |
|---|---|---|
| Immediate work | Worker.enqueue/2 | Arguments survive a JSON round trip |
| Scheduled work | Worker.enqueue_at/3 | UTC timestamp and intended local time |
| Retries | max_retries and timeout | Idempotent external effects |
| Critical and bulk queues | Shared priority bands | Rotation under sustained load |
| Failed work | Dead letters | Manual recovery and audit history |

Keep old Redis keys separate. Drain old scheduled jobs and retries under the old worker code. Record the source ID alongside the destination ID for any manual replay.

## Cutover checklist

1. Restore a snapshot into an isolated stack. Record backlog, oldest wait and completed job counts.
2. Verify a full retry, a worker crash after a side effect and a temporary store outage.
3. Change one producer. Compare completion counts against business records and watch duplicate effects.
4. If results diverge, pause new submissions and reconcile uncertain IDs before switching the producer back.
5. Retire the previous queue only after scheduled, retry and dead-letter inventories have been reconciled.
