# Kiqside 8 release checks

- Repeat paced and saturated benchmarks on dedicated machines. Publish the hardware, payload, concurrency, P95 wait and Redis command count alongside each run.
- Verify the 72-hour, seven-day, ten-million-job and 100-million-job logs for a drained queue before declaring the release stable.
- Rehearse replica failover across independent hosts and check recovery of uncertain external effects.
- Validate the configured OIDC provider, alert destinations and Kubernetes autoscaling in their deployment environments.
- Verify the signed image and scan results, then install both published packages in a clean Phoenix project.
