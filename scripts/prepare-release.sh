#!/usr/bin/env bash
# Run at the root of the exact commit being packaged.
set -euo pipefail
fail() { echo "$*" >&2; exit 1; }
[[ $# == 2 || $# == 3 ]] || fail "Usage: $0 vVERSION NEW_DIRECTORY [STABLE_EVIDENCE_DIRECTORY]"
version=${1#v}
out=$2
[[ $1 == v* && $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-rc\.[1-9][0-9]*)?$ ]] || fail "Expected vX.Y.Z or vX.Y.Z-rc.N"
[[ ! -e $out && ! -L $out ]] || fail "Use a new output directory"
revision=$(git rev-parse HEAD)
[[ -z $(git status --porcelain) ]] || fail "Commit changes before packaging"
for project in . kiqside_web deploy/host; do
  grep -Fq "version: \"$version\"" "$project/mix.exs" || fail "Version mismatch in $project"
done
grep -Fq "{:kiqside, \"~> $version\"}" kiqside_web/mix.exs || fail "Check the dashboard dependency"
grep -Fxq "appVersion: \"$version\"" deploy/kiqside/Chart.yaml || fail "Check the Helm appVersion"
cmp docs/openapi.json deploy/host/priv/openapi.json
python3 -c 'import json,sys;sys.exit(json.load(open("docs/openapi.json"))["info"]["version"] != sys.argv[1])' "$version"
mkdir -p -- "$(dirname -- "$out")"
stage=$(mktemp -d -- "$out.tmp.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
if [[ $version == *-rc.* ]]; then
  [[ $# == 2 ]] || fail "Candidate packages do not carry stable evidence"
else
  [[ $# == 3 ]] || fail "Stable releases require four endurance logs"
  cp -- "$3"/{volume,stress,soak,week}.log "$stage/"
  python3 scripts/endurance-report.py --release --revision "$revision" "$stage"/{volume,stress,soak,week}.log
fi
MIX_ENV=dev mix hex.build
(cd kiqside_web && MIX_ENV=prod mix hex.build)
cp "kiqside-$version.tar" "kiqside_web/kiqside_web-$version.tar" docs/openapi.json "$stage/"
[[ $(git rev-parse HEAD) == "$revision" && -z $(git status --porcelain --untracked-files=no) ]] || fail "Sources changed during packaging"
(cd "$stage" && LC_ALL=C sha256sum -- * >SHA256SUMS && sha256sum -c SHA256SUMS)
mv -T -- "$stage" "$out"
echo "Prepared $1 at $revision in $out"
