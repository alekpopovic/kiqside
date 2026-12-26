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

## Release procedure

Set up a protected GitHub environment named `hex` with a scoped `HEX_API_KEY` and required reviewers. Enable Actions only in accordance with repository policy. Verify both package owners and versions on Hex, run the integration, CI and documentation checks, and update the changelog. Publishing a stable GitHub Release with a matching `vMAJOR.MINOR.PATCH` tag triggers publication. A normal push never publishes a package.

The workflow publishes core first. In case of partial publication, check Hex before retrying. To publish only a missing dashboard package, run `MIX_ENV=prod mix hex.publish package` from `kiqside_web` at the verified release commit.

From the repository root run `MIX_ENV=test mix kiqside.ci` with REDIS_URL and
KIQ_TEST_PG pointing to disposable local databases. Add `--integration` for
Docker, Redis Cluster, Sentinel, restart, proxy, Helm and Prometheus checks.
Use a local Redis URL with an explicit port for the proxy check. Generate notes
for review with `bash scripts/changelog.sh BASE_COMMIT`.

## Full verification

Run `bash scripts/verify.sh` from the checkout root on a development machine.
Install Elixir 1.18+ with OTP 27, Hex, Rebar, the Phoenix project generator
(`mix phx.new`), Docker with Compose, Redis server and CLI, Helm, Python 3,
Node 20+, npm, curl, OpenSSL, Git and a C/C++ toolchain with CMake. Allow
network access for package downloads and install Chromium system libraries.
Set `CHROMIUM_PATH` to use an existing executable.

The script allocates disposable Redis and PostgreSQL containers and a
separate Compose project. Leave ports 14000 and 13000 available or set
`VERIFY_PORT` and `VERIFY_GRAFANA_PORT`. The cluster and Sentinel checks
also use local ports in the 17400 and 17500 ranges. The script exercises
storage failures, installs both archives in a fresh Phoenix app, builds the
versioned image locally and runs a browser test. It removes the temporary
project on exit. No image or package is published.

## Triage

Use [Discussions](https://github.com/alekpopovic/kiqside/discussions) for questions. Include a minimal reproduction with bug reports. Label issues by area using `storage`, `dashboard`, `performance` or `operations`. Track release blockers in the [8.0.0 milestone](https://github.com/alekpopovic/kiqside/milestone/1). Review dependency changes before merging, including updates to browser tools and the host image.
