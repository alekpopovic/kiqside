# 04 · Stable qualification runbook

The roadmap placed stable and Hex publication on hold. Preserve that state unless the maintainer explicitly reopens qualification. Use a clean, dedicated release checkout. Run the tracker from the development checkout. Keep its progress changes, lab evidence and unrelated edits outside the frozen release worktree. Follow scripts/prepare-release.sh and .github/workflows/release.yml as the source of truth. Do not silently weaken their checks.

1. Review the RC5 findings. Verify three mix.exs versions, dashboard core constraint, chart appVersion, both OpenAPI files, supported SDKs, tests and clean-install recipe. Build a dry RC in an isolated path. Check disk headroom, CPU, memory, log rotation and available time.
2. Freeze the final stable commit, including version metadata. Retain its full hash. A change, even to docs on this commit, requires new evidence. Create a fresh absolute directory outside the repository. Use the following Bash fragment once per authorized mode on dedicated capacity. Set MODE to volume, stress, soak or week as assigned. Never reuse an existing destination.

```bash
set -euo pipefail
: "${EVIDENCE:?absolute new evidence directory outside checkout}"
: "${FROZEN:?reviewed full SHA}"
case "${MODE:?}" in volume|stress|soak|week) ;; *) exit 2 ;; esac
test -z "$(git status --porcelain)"
test "$(git rev-parse HEAD)" = "$FROZEN"
test -d "$EVIDENCE"
set -o noclobber
bash scripts/endurance.sh "$MODE" >"$EVIDENCE/$MODE.log" 2>"$EVIDENCE/$MODE.stderr"
test "$(git rev-parse HEAD)" = "$FROZEN"
test -z "$(git status --porcelain)"
python3 scripts/endurance-report.py --revision "$FROZEN" "$EVIDENCE/$MODE.log"
```

3. Validate volume 10M, stress 100M, soak 72h and week 7d. The native script uses ephemeral Redis without durability. It tests endurance only. PostgreSQL durability and failover need separate evidence. Inspect server health and memory trends alongside parser output. A crash or truncated run starts a fresh attempt. Preserve all failures.
4. After all four, in the same clean checkout use a previously nonexistent STAGE directory and the reviewed VERSION with leading v.

```bash
python3 scripts/endurance-report.py --release --revision "$FROZEN" "$EVIDENCE"/{volume,stress,soak,week}.log
bash scripts/prepare-release.sh "$VERSION" "$STAGE" "$EVIDENCE"
(cd "$STAGE" && sha256sum -c SHA256SUMS)
```

5. Review package contents and install locally. Verify the image and release assets. The maintainer controls the protected environment, tag and release. Publishing the non-prerelease on GitHub invokes Hex publication. Attach native logs before that event. Do not retry a partial publish without verifying both packages. Follow with a clean Hex install, first worker, dashboard and rollback test.

Reuse the whole procedure on a new revision for each later stable line. One tracker instance records one initial v8.0 freeze. Record additional release runs in new evidence directories under their own release manifests.
