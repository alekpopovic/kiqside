#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf -- "$out"' EXIT
(cd sdk/python && python3 -B -m unittest)
(cd sdk/go && go test ./...)
tsc --target es2022 --module commonjs --strict --outDir "$out" sdk/typescript/client.ts
node sdk/typescript/test.cjs "$out/client.js"
