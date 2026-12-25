#!/usr/bin/env bash
set -euo pipefail
base=${1:-$(git describe --tags --abbrev=0 HEAD^)}
git merge-base --is-ancestor "$base" HEAD
printf '## Changes since %s\n\n' "$base"
git log --reverse --no-merges --format='* %s (%h)' "$base..HEAD"
