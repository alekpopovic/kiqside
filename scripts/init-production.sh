#!/usr/bin/env bash
set -euo pipefail
umask 077
set -o noclobber
dir=${XDG_CONFIG_HOME:-"$HOME/.config"}/kiqside
mkdir -p "$dir"
file=$dir/production.env
if [[ -e $file || -L $file ]]; then
  echo "Existing $file retained"
  exit 0
fi
admin=$(openssl rand -hex 24)
grafana=$(openssl rand -hex 24)
postgres=$(openssl rand -hex 24)
secret=$(openssl rand -hex 64)
printf 'ADMIN_PASSWORD=%s\nGRAFANA_PASSWORD=%s\nPOSTGRES_PASSWORD=%s\nSECRET_KEY_BASE=%s\n' \
  "$admin" "$grafana" "$postgres" "$secret" >"$file"
echo "Created $file with private permissions"
