#!/usr/bin/env bash
# Supply the name of an existing managed key. Never put a token in argv or stdout.
set -euo pipefail
umask 077
name=${1:?Specify a managed API key name}
[[ "$name" =~ ^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,63}$ ]]
dir="${XDG_CONFIG_HOME:-$HOME/.config}/kiqside/keys"
mkdir -p "$dir"
[[ ! -L "$dir" && -O "$dir" ]]
chmod 700 "$dir"
exec 9>"$dir/.$name.lock"
flock -n 9
next="$dir/.$name.next"
if [[ ! -e "$next" ]]; then
  ( set -o noclobber; openssl rand -hex 32 >"$next" )
fi
[[ -f "$next" && -O "$next" && ! -L "$next" ]]
grep -qxE '[0-9a-f]{64}' "$next"
# A retained candidate permits an idempotent retry if the container disconnects.
docker compose exec -T -e "ROTATE_KEY_NAME=$name" web /app/bin/kiqside_host eval '
  for app <- [:ecto_sql,:postgrex], do: Application.ensure_all_started(app)
  {:ok,_}=KiqsideHost.Repo.start_link()
  :ok=KiqsideHost.Accounts.rotate(System.fetch_env!("ROTATE_KEY_NAME"),String.trim(IO.read(:stdio,:line)))
' <"$next" >/dev/null
mv -fT "$next" "$dir/$name"
echo "Rotated managed key $name. Reload consumers from $dir/$name."
