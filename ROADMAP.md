# Next engineering milestones

1. Measure sustained throughput and memory at realistic payload sizes on each backend. Compare PostgreSQL snapshot locking with normalized job rows and indexed reservation queries.
2. Extend portable storage with persistent history and metrics. Keep contract tests shared across backends.
3. Add rolling key rotation, persistent cross-node dashboard access policies and retention jobs for published outbox rows.
4. Test unscheduled node loss, slow replicas and split networks in a dedicated environment. Record recovery latency and duplicates.
