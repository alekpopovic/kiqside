# Kiqside 8 release checks

- Repeat paced and saturated benchmarks on dedicated machines. Publish the hardware, payload, concurrency, P95 wait and Redis command count alongside each run.
- Verify the 72-hour, seven-day, ten-million-job and 100-million-job logs for a drained queue before declaring the release stable.
- Rehearse replica failover across independent hosts and check recovery of uncertain external effects.
- Validate the configured OIDC provider, alert destinations and Kubernetes autoscaling in their deployment environments.
- Verify the signed image and scan results, then install both published packages in a clean Phoenix project.

## Stable release evidence

Freeze a clean stable-version commit before testing. Capture the complete stdout of each run with `bash scripts/endurance.sh MODE > MODE.log` for volume, stress, soak and week. Run the following from that exact checkout.

```sh
python3 scripts/endurance-report.py --release --revision "$(git rev-parse HEAD)" volume.log stress.log soak.log week.log
```

Review the logs, attach them to the stable GitHub release draft and publish only after all checks pass. The Hex workflow repeats the verification against the tagged commit. Logs for an earlier release candidate cannot qualify a later build. Prereleases skip Hex.
