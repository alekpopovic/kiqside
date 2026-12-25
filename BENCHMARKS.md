# Queue benchmarks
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
