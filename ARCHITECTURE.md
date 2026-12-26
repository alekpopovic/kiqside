# Runtime architecture

![A worker holds a renewable lease until it acknowledges the job](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/lifecycle.svg)

| Store | Choose it for | Plan for |
|---|---|---|
| Redis | Shared queues and Lua transitions | Persistence, memory limits and recovery after failover |
| PostgreSQL | SQL operations alongside application data | Pool sizing, indexes and migration windows |
| ETS | Tests and disposable single-node work | Loss of queued data when the owner stops |

The application supervises the configured storage children, registries, task supervisor and one processor group per tenant. Each processor runs one monitored job at a time. A reservation has a unique token. Only its current owner may renew or finish it. Losing the reply to a successful write leaves the client uncertain about the outcome.

## Storage contract

`Kiqside.Storage` describes queue operations. Redis uses `Kiqside.Storage.Adapter` for transport and Lua for atomic transitions. Pending jobs live in a hash. Queues and schedules hold references. The active hash and expiry sorted set track leases. Acknowledgement stores any output, updates history, releases waiting children and frees capacity. Redis Cluster uses one hash slot per namespace and tenant.

ETS partitions tenants across private table owners and serializes transitions within a partition with indexes for jobs, queue order, timers and dependency edges. PostgreSQL stores jobs, results, windows, events, counters and metadata separately. Reservations use FOR UPDATE SKIP LOCKED. Configured capacity and rate limits serialize claims for the affected queue. All three backends support history, audit and outcome metrics. Redis and PostgreSQL provide batched reservations and node heartbeats. The idempotency middleware requires Redis.

## Delivery boundaries

A database commit, a Redis write and a worker’s external side effects are separate operations. The outbox reduces the risk of losing a committed submission. Retry windows and fencing cannot guarantee exactly-once effects. Use transactional business keys or an external idempotency mechanism. A new namespace, restored backup or lost Redis counter can reset fencing order.
