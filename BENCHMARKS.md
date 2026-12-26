# Queue benchmarks

## Redis command budget

The same 15,000-job burst used 21.21 commands per job before batching, 12.49 with batched acknowledgements and 5.71–5.75 with batched reservations. The four runs of b9fa6d9 completed 6,996–7,899 jobs/s on a shared Intel i5-8265U with three BEAM schedulers. The initial run reached 8,084 jobs/s. Lower command volume did not establish higher throughput. [Raw samples](https://github.com/alekpopovic/kiqside/blob/main/docs/benchmarks.js) include P95, P99, CPU and memory.

Batching producer writes in 4cb7e30 reduced this further to 2.77–3.01 commands/job in three runs on the same shared machine. With endurance tests competing for CPU these runs completed 4,727–5,636 jobs/s with P95 queue wait of 2.11–2.55 s. Use the [interactive comparison](https://www.alekpopovic.com/kiqside/guide.html#runs) for each sample. New JSON reports also include VM-wide reductions/job, garbage collections, reclaimed words and online schedulers.

Run against an isolated Redis with 32 workers and 32 slots per batch. INFO counters include other clients. The four-command budget only applies to unpaced bursts on an unrestricted queue.

```sh
WORKERS=32 BATCH_SIZE=32 MAX_COMMANDS_PER_JOB=4 MIX_ENV=test mix run --no-start bench/load.exs 15000
```

For extended verification, run `bash scripts/endurance.sh week` and `bash scripts/endurance.sh stress` separately with stdout redirected to individual logs. These start disposable Redis servers for seven days and 100 million jobs respectively. Check both logs with `python3 scripts/endurance-report.py week.log stress.log`. Only a final verified count and a drained queue pass.

## Redis latency at two arrival rates

![Two queue latency charts with independent scales](https://raw.githubusercontent.com/alekpopovic/kiqside/main/docs/assets/latency.svg)

| Arrival pattern | Completed/s | P50 | P95 | P99 | Redis commands/job |
|---|---:|---:|---:|---:|---:|
| Paced at 200/s | 200 | 1.033 ms | 1.399 ms | 1.794 ms | 33.64 |
| Bulk burst | 4,634 | 515.168 ms | 876.302 ms | 907.277 ms | 21.26 |

Both runs used the core at [085b4ff](https://github.com/alekpopovic/kiqside/commit/085b4ff) on a shared machine with a dedicated Redis process and three BEAM schedulers. Each submitted 5,000 jobs. The burst submitted all jobs in 186 ms. Most jobs waited behind earlier submissions. The paced producer spread them over 25 seconds. Neither run establishes a production capacity guarantee.

Set REDIS_URL to a disposable instance. Reproduce the two runs with the same worker and batch limits.

```sh
export MIX_ENV=test WORKERS=32 BATCH_SIZE=32 ERL_FLAGS="+S 3:3"
RATE=200 REPORT=paced.json mix run --no-start bench/load.exs 5000
RATE=0 REPORT=burst.json mix run --no-start bench/load.exs 5000
```

[Raw results](https://github.com/alekpopovic/kiqside/tree/main/docs/assets/runs) · [Weekly comparisons](https://github.com/alekpopovic/kiqside/actions/workflows/benchmark.yml)

## Local Redis samples during v4 development

Measurements include submission and queueing through entry into the worker.
The worker only sends a timing sample. Each run verifies IDs and waits for the
queue to drain. These single runs use 32 workers, batch size 32, four BEAM
schedulers and a local disposable Redis. Use your own payloads before sizing.

| Input | Jobs | Completed/s | P95 ms | P99 ms |
|---|---:|---:|---:|---:|
| Paced at 500/s | 5,000 | 499 | 5.52 | 10.45 |
| Bulk burst | 100,000 | 4,034 | 21,815 | 22,728 |
| Bulk burst | 1,000,000 | 3,405 | 247,767 | 259,647 |

The burst samples were taken at b71089e. Producers outpaced consumers throughout
submission. The throughput goal of 10,000/s and latency goals of 50/150 ms at
P95/P99 remain open under saturation. The paced sample measures light load,
with one producer and independent enqueue calls. To reproduce, set REDIS_URL
to an isolated instance and run from the repository root.

    MIX_ENV=test WORKERS=32 BATCH_SIZE=32 RATE=500 mix run --no-start bench/load.exs 5000
    MIX_ENV=test WORKERS=32 BATCH_SIZE=32 mix run --no-start bench/load.exs 100000
    MIX_ENV=test WORKERS=32 BATCH_SIZE=32 mix run --no-start bench/load.exs 1000000

## Version 5 development comparison

Each cell below is a median of three 10,000-job bursts. We alternated the
version 4 baseline (7f86f59) and version 5 development code (44ec3d6) on
the same local Redis with four BEAM schedulers. Two endurance tests used
separate Redis instances on the same host. These samples include contention.
They do not establish a production capacity limit.

| Workers | Batch | Baseline jobs/s | New jobs/s | Baseline P95 ms | New P95 ms |
|---:|---:|---:|---:|---:|---:|
| 5 | 1 | 1,757 | 1,577 | 4,833 | 5,655 |
| 32 | 32 | 2,861 | 3,009 | 2,968 | 2,781 |

The small configuration regressed by 10.2%. The larger configuration gained
5.2%, but individual runs ranged from 2,363 to 3,570 jobs/s. A separate
5,000-job run paced at 500/s with 32 workers completed 498/s, with P95
5.86 ms and P99 9.77 ms. The 5 ms P95 and 10,000/s goals remain open.
Use a dedicated machine for release decisions.

    WORKERS=5 BATCH_SIZE=1 bash scripts/compare.sh 7f86f59 10000
    WORKERS=32 BATCH_SIZE=32 bash scripts/compare.sh 7f86f59 10000

## Endurance checks

Run each command on its own disposable Redis with REDIS_URL set and no
other consumers. Leave space for retained results. The first run verifies
a fixed count in windows and the second samples smaller windows every five
seconds plus processing time. Each window verifies the sequence of worker
invocations. A window alone does not prove final acknowledgement.

    mkdir -p tmp
    MIX_ENV=test JOBS=10000000 mix run --no-start bench/endurance.exs >tmp/count.log 2>&1
    MIX_ENV=test WINDOW=100 SECONDS_TO_RUN=86400 mix run --no-start bench/endurance.exs >tmp/day.log 2>&1

Check the exit status, the final verified count and the Drained marker
before reporting completion. Use the last JSON row for progress only.

    python3 scripts/endurance-report.py tmp/count.log tmp/day.log

The report shows sampled peak memory and the most recent window latency.
It exits successfully only when every log contains a matching verified
count and drain marker. Compare the count and elapsed time with your own
targets. The measured span excludes the first window and final drain.

## Development comparison for 6.0

Three alternating local runs per revision used four BEAM schedulers, 10,000
jobs, five processors and batch size one. Throughput varied significantly.

| Revision | Jobs/s per run | Median jobs/s | Median P95 (µs) |
| --- | --- | ---: | ---: |
| 9164bf0 | 3726, 1930, 2656 | 2656 | 3362420 |
| 412f6ef | 2506, 3854, 4216 | 3854 | 2165683 |

A separate paced run with 5,000 jobs, 32 processors, batch size 32 and
500 submissions/s delivered 499 jobs/s, P95 5,274 µs and P99 9,056 µs.
These results do not demonstrate 10,000 jobs/s or paced P95 under 5 ms.
Repeat on a dedicated host with the final build and representative work.

## Same-host comparison

Three sequential runs on a shared Intel i5-8265U used disposable Docker stores, 5,000 jobs per engine, 32 workers and producer chunks of 250. Elixir 1.19.5 used three BEAM schedulers. Each worker returned an ID and a monotonic queue wait to its own process. These are medians across runs of [the comparison scripts](https://github.com/alekpopovic/kiqside/tree/main/bench/comparison) with [individual samples](https://github.com/alekpopovic/kiqside/blob/main/bench/comparison/samples.json).

| Engine | Store | Jobs/s | P95 wait |
|---|---|---:|---:|
| Kiqside | Redis 8 | 4,463 | 896.226 ms |
| Sidekiq | Redis 8 | 6,224 | 626.849 ms |
| Oban | PostgreSQL 17 | 2,399 | 1,434.684 ms |

Treat this as a local smoke comparison. Kiqside waits for a drained queue, Oban for committed completions and Sidekiq for the last worker callback. Kiqside uses concurrent bulk producers. The other scripts submit chunks sequentially. The engines have different delivery, persistence and polling costs. These results cannot establish a general ranking.

Run `bash bench/comparison/run.sh` after installing project test dependencies, Docker, Ruby with Sidekiq 7.3.10 and GNU timeout. The standalone Elixir script installs Oban 2.21.1 without changing project dependencies. The runner creates fresh PostgreSQL and Redis containers and removes them on exit.

## Worker concurrency

Run `bash bench/concurrency.sh` with Docker and Mix. Each burst starts a fresh Redis 8 container bound to loopback. Reports go to `tmp/concurrency` by default.

| Workers | Jobs/s | P95 queue wait | P99 queue wait | Redis commands/job |
|---:|---:|---:|---:|---:|
| 50 | 4,854 | 2,544 ms | 2,635 ms | 2.89 |
| 100 | 5,740 | 1,991 ms | 2,098 ms | 2.80 |
| 500 | 4,288 | 2,607 ms | 2,765 ms | 2.76 |
| 1000 | 3,511 | 3,313 ms | 3,337 ms | 2.76 |
| 2000 | 5,400 | 1,927 ms | 1,962 ms | 2.77 |

[Raw samples](https://www.alekpopovic.com/kiqside/concurrency.json) for the RC5 development cycle used a shared i5-8265U, three online BEAM schedulers, batch size 32 and 15,000 jobs containing a sequence number and submission timestamp. Each row is one burst with ongoing soak tests on the same host. Repeat with the target production payload and sustained arrival rate before choosing a pool size.

## Single consumer storage comparison

With disposable REDIS_URL and KIQ_TEST_PG databases, run `MIX_ENV=test mix run --no-start bench/stores.exs`. The [sample](https://www.alekpopovic.com/kiqside/stores.json) measures one batch of 1,000 identical empty jobs followed by sequential reservations and acknowledgements. Each adapter must preserve FIFO order and drain fully. Memory deltas and collections cover the entire VM. ETS is volatile and database durability settings affect these figures.
