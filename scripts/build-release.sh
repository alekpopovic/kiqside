#!/usr/bin/env bash
set -euo pipefail
version=$(sed -n 's/^ *version: "\([^"]*\)",$/\1/p' mix.exs)
test -n "$version"
grep -Fq "version: \"$version\"" kiqside_web/mix.exs
grep -Fq "version: \"$version\"" deploy/host/mix.exs
MIX_ENV=dev mix hex.build
(cd kiqside_web && MIX_ENV=prod mix hex.build)
docker build --label "org.opencontainers.image.revision=$(git rev-parse HEAD)" \
  -t "kiqside-host:$version" .
