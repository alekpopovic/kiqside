# Kiqside development roadmap

Start from [8.0.0-rc.5](https://github.com/alekpopovic/kiqside/releases/tag/v8.0.0-rc.5) (`d3f6965`). Stable 8.0.0 and Hex publication are on hold. The 72-hour and seven-day runs are deferred for this development cycle.

## 1. Finish the RC5 checks

- [ ] Review the local 10-million-job run (`volume`). After it passes, verify that the queued 100-million-job run (`stress`) starts. Check existing logs before launching another run.
- [ ] Verify each completed log against the RC5 commit. Require the expected job count, `passed: true` and `drained: true`. Record peak BEAM memory and final P95 latency in [BENCHMARKS.md](BENCHMARKS.md) with the machine configuration.
- [ ] Investigate the local disk warning with `make doctor` and `docker system df`. Preserve database volumes, backups and active test logs. Confirm that free space exceeds 10% and the next scheduled disk check succeeds.

Run these commands from the repository root as each log becomes available. The paths refer to the original test machine.

```bash
rc=$(git rev-parse 'v8.0.0-rc.5^{commit}')
python3 scripts/endurance-report.py --revision "$rc" tmp/bench-rc5/volume.log
python3 scripts/endurance-report.py --revision "$rc" tmp/bench-rc5/stress.log
```

## 2. Develop the next candidate

| Priority | Work | Acceptance check |
| --- | --- | --- |
| High | Exercise simultaneous automatic and manual retries at the tenant quota boundary on Redis, PostgreSQL and ETS. | The limit holds, a job is admitted at most once and a rejected replay can proceed after capacity returns. |
| High | Repeat paced and saturated benchmarks on dedicated machines. | Publish hardware, payload, concurrency, throughput, P95 wait, memory and Redis commands per job alongside the RC5 baseline. |
| Medium | Complete Serbian and Croatian dashboard translations. | Check all 16 routes, including empty states, errors and confirmations. Repeat mobile, keyboard and accessibility tests. |
| Medium | Check API compatibility across the five SDKs and both example plugins. | Run `bash scripts/check-sdk.sh` and `mix test test/plugin_catalog_test.exs`. Document any changed response or compatibility range in [UPGRADING.md](UPGRADING.md). |

Test each change, commit it separately and push it before starting the next step. Record the commit and verification results when closing an item.

## 3. Validate deployment environments

These checks depend on access to the target environments. Keep them open until the corresponding infrastructure is available.

- [ ] Rehearse Redis and PostgreSQL failover across independent hosts. Record recovery time, stale lease rejection and the outcome of an uncertain external effect.
- [ ] Configure a staging Kubernetes namespace and external metrics adapter. Run `bash scripts/check-scaling.sh`, then demonstrate scale-up and scale-down using queue depth and oldest ready job age.
- [ ] Verify OIDC sign-in and role restrictions with the target identity provider. Trigger and resolve a test alert at the intended destination.
- [ ] Once an S3 bucket and prefix are available, restore an uploaded backup into an isolated environment and verify the recovered data. Follow [OPERATIONS.md](OPERATIONS.md).

## 4. Qualify stable 8.0.0 when long runs resume

Freeze a clean stable-version commit. Create an empty directory with `mkdir -p tmp/stable-evidence`. Capture stdout separately for `volume` (10 million jobs), `stress` (100 million jobs), `soak` (72 hours) and `week` (seven days) with `bash scripts/endurance.sh MODE > tmp/stable-evidence/MODE.log`. All four logs must identify the exact stable commit. Earlier RC logs cannot qualify it.

```bash
python3 scripts/endurance-report.py --release --revision "$(git rev-parse HEAD)" tmp/stable-evidence/{volume,stress,soak,week}.log
```

- [ ] Prepare the stable packages with `bash scripts/prepare-release.sh v8.0.0 tmp/stable-assets tmp/stable-evidence` from the tested checkout. Use a fresh output directory. Verify checksums and install both packages in a clean Phoenix project.
- [ ] Confirm that the GitHub `hex` environment has `HEX_API_KEY`. Attach the verified logs and packages to the stable GitHub release draft. Review CI and release evidence before publishing.
- [ ] Verify the signed provenance of the tagged image and vulnerability scan. Confirm both Hex packages install together and the dashboard loads. Prereleases skip Hex.
