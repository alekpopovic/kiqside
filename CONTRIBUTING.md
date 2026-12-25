# Contributing

Run `docker compose up -d` for disposable local services. Use a separate namespace for each test run. The test configuration already does this for Mix.

```sh
export MIX_ENV=test
export KIQ_TEST_PG=postgres://postgres:local_example@127.0.0.1:5432/postgres
mix deps.get
mix format --check-formatted
mix compile --warnings-as-errors
mix test --cover
mix credo --strict
mix dialyzer
mix run --no-start bench/mutations.exs
(cd kiqside_web && mix deps.get && mix test --no-start)
```

Keep production data out of fixtures. Cover changes to job transitions in the appropriate backend tests. Describe how older queued jobs will behave after an upgrade. Run `bash bench/cluster.sh` and `bash bench/sentinel.sh` after transport changes. Use the private reporting process in SECURITY.md for sensitive findings.
