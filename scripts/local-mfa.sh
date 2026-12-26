#!/usr/bin/env bash
# Create a persistent key once. Never print or overwrite existing key material.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
set -o noclobber
file=.kiqside.local.env
if [[ -e "$file" || -L "$file" ]]; then
  echo "Existing $file retained"
  exit 0
fi
key=$(openssl rand -hex 64)
printf 'SECRET_KEY_BASE=%s\n' "$key" >"$file"
echo "Created $file. Store a private backup before enrolling users."
