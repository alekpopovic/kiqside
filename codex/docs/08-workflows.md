# 08 · Workflow reliability

Kiqside.Flow already has preview, simulation, signals, approvals, append and downstream replay. Workflow and Saga already handle dependency ordering and sequential compensation. Extend compatible paths and preserve experimental flags. Do not rebuild the existing editor.

- Version each normalized plan. Track step IDs separately from logical names and execution attempts. Compare unresolved, skipped, cancelled and dead branches. A simulation has no side effects and must admit uncertainty for missing results, deadlines and external signals.
- A replay creates a new execution linked to the source. Preserve the original immutable audit history. Check retention on upstream results at preview and at submit. Require an explicit decision for chargeable jobs, expired approvals and partial compensation.
- Compensate only completed steps in reverse topological order. A dependent undo must succeed before an earlier prerequisite undo. Use an idempotent operation key per reverse action. Leave a failed compensation visible as needs intervention. Never infer reversal of an already performed external payment.
- Validate with a diamond graph plus an unrelated branch, a paused approval, two simultaneous operators, failed compensation, expired result and a version update between preview and execute. Keep screenshots and incident summaries free of arguments and customer identifiers.
