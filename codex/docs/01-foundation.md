# 01 · Reliability baseline

Read ROADMAP.md, ARCHITECTURE.md and the relevant workflow first. The RC5 tag and current main have different commits. Old logs may explain behavior, but cannot qualify stable. Keep work streams on reviewed feature branches off main. A separate release worktree allows the immutable candidate to run while independent work continues.

| Boundary | Observation required |
|---|---|
| Enqueue | Compare persisted IDs, business keys and accepted receipts. Timeouts may leave an unknown write. |
| Claim | Only the current unexpired reservation can finish or renew. Distinguish duplicate execution from duplicate committed effects. |
| Expiration | Recovery eventually permits progress when storage and processors are healthy. Record time to a successful successor. |
| Failure | Quota, retry, cancellation and dependency edges transition together, or report a recoverable state. |
| Upgrade | Old readers remain viable until all writers emit only supported versions. Include a snapshot restore rehearsal. |

Check actual supported versions from CI. Reference coverage includes Redis 7/8, PostgreSQL 16/17 and single-node ETS. Include mixed clients and at least two independent BEAM VMs for distributed claims. Include real PostgreSQL tests via KIQ_TEST_PG. Use test/processor_test.exs, test/distributed_test.exs and test/backend_test.exs as entry points. Typical local sequence after isolated configuration:

```sh
mix deps.get
mix format --check-formatted
MIX_ENV=test mix compile --warnings-as-errors
mix test --cover
mix credo --strict
MIX_ENV=test mix dialyzer
mix docs --warnings-as-errors
(cd kiqside_web && mix deps.get && mix test --no-start)
python3 scripts/test-endurance.py
```

Check paths and external service prerequisites before invoking scripts. Store redacted logs outside the checkout. A missing backend is a gap, never a passing integration.
