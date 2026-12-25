# Runtime architecture

The application supervises the configured storage children, registries, task supervisor and one processor group per tenant. Each processor runs one monitored job at a time. A reservation has a unique token. Only its current owner may renew or finish it. Losing the reply to a successful write leaves the client uncertain about the outcome.

## Storage contract

`Kiqside.Storage` describes queue operations. Redis uses `Kiqside.Storage.Adapter` for transport and Lua for atomic transitions. Pending jobs live in a hash. Queues and schedules hold references. The active hash and expiry sorted set track leases. Acknowledgement stores any output, updates history, releases waiting children and frees capacity. Redis Cluster uses one hash slot per namespace and tenant.

ETS serializes transitions in a private table owner. PostgreSQL locks a JSONB row per namespace. Both use the same state transition functions. They suit small queues. Reads and writes can scan the queue, and PostgreSQL rewrites changed snapshots. Redis-specific history, monitoring, batch leases and idempotency middleware require the Redis backend.

## Delivery boundaries

A database commit, a Redis write and a worker’s external side effects are separate operations. The outbox reduces the risk of losing a committed submission. Retry windows and fencing cannot guarantee exactly-once effects. Use transactional business keys or an external idempotency mechanism. A new namespace, restored backup or lost Redis counter can reset fencing order.
