# Follow-up work after the version 7 development milestone

1. Measure progress toward 10,000 jobs/s and paced P95 below 5 ms on dedicated hardware. Profile both saturated and paced loads with realistic payloads across stores.
2. Repeat network and replica lag tests across independent hosts. Record the final ten-million-job and 24-hour runs on a pinned release candidate.
3. Extend upgrade fixtures for legacy submissions whose execution history has expired. Require evidence of the external outcome before replay.
4. Verify package installation against the published core before publishing the dashboard. Keep publication separate from Git pushes.
5. Verify OIDC with deployment-specific issuer credentials and run the chart on a real metrics-enabled cluster. Review admin sessions across web replicas.
6. Extend the bounded inventory and history samples with indexed pagination. Evaluate queue-wide ranking beyond the current priority-sorted submission groups.
