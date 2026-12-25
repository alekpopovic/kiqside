# Follow-up work after 4.0

1. Profile saturated Redis runs against the recorded burst and paced samples in BENCHMARKS.md. Compare realistic payload sizes and sustained capacity across all three backends.
2. Add retention and archival for managed workflow definitions with a check for outstanding dependencies.
3. Reconcile interrupted workflow submissions automatically using the recorded job IDs.
4. Extend failure tests to prolonged network partitions and slow replicas across independent hosts.
