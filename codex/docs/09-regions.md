# 09 · Multi-region and disaster recovery

Deliver a staged active/passive reference topology for a tenant. Different tenants may have different home regions. Simultaneous writes for the same tenant in multiple regions are outside the initial guarantee. Retain the existing single-region default. Implement a local authority simulator first. Production qualification needs independent failure domains, a reviewed quorum-backed authority, support for enforceable old-writer fencing and actual drills.

| Stage | Entry condition | Refusal behavior |
|---|---|---|
| Prepare | Known ownership generation and inventory of all producers, cron, outbox and remote sessions | Unknown path holds promotion |
| Freeze | Admission disabled and pending external effects listed | Stop adding work |
| Fence | Previous writer demonstrably isolated at infrastructure level, expired grants and old connections invalidated | No new authority |
| Verify | Destination schema, restore and replay position within approved loss budget | Keep destination isolated |
| Promote | Higher durable epoch and destination-only write controls | Freeze on ambiguous grant |
| Reconcile | Verify canary, stale ACK rejection, missing IDs, workflow cursors and effects | Quarantine uncertain effects |
| Resume | Operators confirm staged traffic and agreed SLO | Hold or transition to a higher epoch |

Every write path must obey the fence at the authoritative transition. A route-cache check or a row stored only on two independent primaries is insufficient. Require a tested way to isolate previous primaries even during partition. A restored primary may carry stale epochs. Never reset the external authority from its backup. Use controlled failback with a new monotonically increasing grant.

Proposed rehearsal targets for planned cuts are zero missing acknowledged jobs and verified service within five minutes. For unplanned loss, start with recovery within fifteen minutes and at most one minute of measured data exposure on an explicitly accepted asynchronous profile. These are hypotheses. For workloads demanding zero loss, fail closed where synchronous durability cannot be demonstrated. Report actual loss count, time window, oldest queued age, business effect reconciliation, queue restoration time and backlog catch-up separately. A successful canary alone is insufficient.

Use specs/dr-cases.csv for independent drills. Keep snapshot backups immutable in the lab. Store manifests without secrets. Stop and isolate on any sign of dual writes, cross-tenant delivery or uncertain ownership. Pause automatic replay until a reviewer resolves ambiguous effects.
