# 07 · Scaling design

Existing Kiqside.Policy, Runtime, Helm HPA and Prometheus output are starting points. Keep them working with new modes disabled. Choose either fixed replicas with adaptive local processors, HPA with stable per-pod width, or an explicitly bounded two-level controller with different update periods. Never allow two independent writers to scale the same dimension.

Proposed first estimator per queue for an eligible ready backlog B, arrivals λ jobs/s, observed successful service time S seconds/job, clearance target D seconds, utilization target u and per-pod worker width W:

```text
desired_slots = ceil((λ + B / D) * S / u)
safe_slots = min(desired_slots, tenant_cap, global_cap, memory_cap, pool_cap)
desired_pods = clamp(ceil(safe_slots / W), min_replicas, max_replicas)
```

All denominators must be positive. Unset caps are unbounded, explicit zero can mean an operator pause depending on the existing API. Account for rate budgets as throughput constraints and surface infeasible deadlines. Feed measured queue eligibility and ready age, excluding future and blocked jobs. Use a robust service estimator and compare with a fixed baseline. Do not count shared queue gauges once per replica. Never sum percentiles. Use weighted histograms or raw samples.

Shadow first. Example starting bounds are 15-second observations, 2 fresh windows before upscaling, at most 2× per minute, 5-minute scale-down stabilization and no scale-in on stale data. Check against observed pod startup time. Simulate 1×, 10×, 1×, pause, unavailable metric and downstream rate saturation. Hold or drain safely during rollouts. Record queue SLO breaches, throughput, replica seconds, memory, active claims and adjustment count.
