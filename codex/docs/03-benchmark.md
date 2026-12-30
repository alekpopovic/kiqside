# 03 · Reproducible comparison protocol

The old same-host sample compared different stores, producer counts and completion boundaries. It cannot establish a ranking against Pro. Keep Redis and ETS as separate capacity studies. Compare same-host PostgreSQL against OSS and licensed Pro separately. Do not inspect proprietary internals. Use supported public APIs and disclose relevant defaults and enabled paid features.

## Preregister before collecting data

Freeze the commit, engine locks, PostgreSQL image and settings, store reset, CPU affinity, memory ceiling, disk class, local networking, payload, job logic, GC settings, producer schedule, worker count, transaction size, pool budget and terminal observer. Use the same logical job mix. Report actual wire bytes, table size, WAL, autovacuum, timeouts and any unavoidable difference. Separate warm-up, restore clean measurement state, sample for a fixed interval or fixed count, then drain. Keep equal persistence and success criteria. Disable neither fsync nor synchronous commit.

| Profile | Starting design | Main metric |
|---|---|---|
| Burst | 100000 IDs, four producers, 32 workers, 250 jobs per request, 256-byte logical payload | Committed jobs/s |
| Paced | 10 minutes at 70% of the slower independently calibrated rate, same client schedule | p95 ready wait |
| Retry | 5% deterministic first-attempt failures, identical backoff schedule and seed | Time to correct terminal state |
| Tenant mix | One heavy and 99 light accounts with equal budgets and arrival traces | Worst sparse-customer wait and fairness |
| Workflow | Matching fan-out, join and callback semantics where supported | Completion latency and operator recovery time |

Use at least 12 independent pairs per profile, with seeded randomized balanced AB/BA order. Run one engine at a time. Use new databases with matched schema warm-up. Capture every trial, failure and exclusion reason. Record clocks and observer overhead. Measure ready wait from eligible committed enqueue to first handler start, with an identical observer and monotonic basis. For retries report attempts, eligible wait and end-to-end latency separately. Use terminal receipts observed after commit for both, with equivalent polling and a fixture ledger. Record p50/p95/p99 and raw distributions separately. Make unsupported profiles explicit.

## JSONL analyzer

Run `python3 tools/compare.py examples/synthetic.jsonl` in this pack. A zero exit code means structurally sound input. Read candidate_for_review for the numerical decision. Each line contains exactly the example fields. Engine is kiqside, oban-oss or oban-pro. The seed is a string. Order is 1 or 2. Provide a different seed per pair. The SHA-256 of the shared signed-off workload file goes in plan_sha256. Each engine gets a stable config_sha256 excluding run-specific seeds and paths. Use a positive integer warmup_s, actual number of jobs, elapsed seconds through final drain, positive latency in milliseconds, aggregate CPU seconds, peak MiB and WAL bytes. offered_rps is an integer, zero for saturation. Review raw logs separately to validate the supplied metadata. The analyzer does not connect to databases or verify licenses.

Advisory thresholds are proposed design targets. Report ratios Kiqside / baseline. Use paired median ratios and a deterministic 10000-resample percentile bootstrap within one scenario. For saturation the lower throughput bound must exceed 1.10 and upper p95 ratio stay below 1.05. For paced tests throughput must retain at least 98% and p95 upper bound be below 0.90. Both require p99 upper bound at most 1.05, CPU/job, peak memory and WAL/job upper bounds at most 1.10, exact ID counts, zero observed lost jobs and duplicate committed effects. Check tenant fairness, retry behavior and fault data separately. Intervals are exploratory per metric, with no simultaneous coverage guarantee. Never aggregate across workload types to infer a universal result.
