#!/usr/bin/env bash
# Install the actual local Hex tarball contents in a fresh Phoenix project.
set -euo pipefail
version=$(sed -n 's/^ *version: "\([^"]*\)",$/\1/p' mix.exs)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/core" "$work/web"
tar -xOf "kiqside-$version.tar" contents.tar.gz | tar -xz -C "$work/core"
tar -xOf "kiqside_web/kiqside_web-$version.tar" contents.tar.gz | tar -xz -C "$work/web"
export MIX_ENV=test
unset MIX_BUILD_PATH MIX_DEPS_PATH
cd "$work"
mix phx.new consumer --no-install --no-ecto --no-mailer --no-assets --no-gettext --no-dashboard
cd consumer
python3 - <<'PY'
from pathlib import Path
p=Path("mix.exs")
s=p.read_text()
pos=s.index("[",s.index("defp deps do"))
s=s[:pos+1]+'''
      {:kiqside, path: "../core", override: true},
      {:kiqside_web, path: "../web"},'''+s[pos+1:]
p.write_text(s)
with open("config/test.exs","a") as f:
    f.write('\nconfig :kiqside, storage: Kiqside.Storage.ETS\n')
PY
cat >test/kiqside_test.exs <<'EX'
defmodule Consumer.KiqsideTest do
  use ExUnit.Case
  defmodule Check do
    use Kiqside.Worker
    def perform([]), do: {:ok, 42}
  end
  test "packages boot in a fresh host" do
    assert {:ok, job} = Check.enqueue([])
    assert Enum.any?(1..100, fn _ ->
      Process.sleep(20)
      Kiqside.result(job.id) == {:ok,42}
    end)
    assert {:ok,stats} = Kiqside.stats()
    assert Kiqside.Web.render(%{stats: stats,__changed__: nil}) |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary() =~ "Kiqside"
  end
end
EX
mix deps.get
mix test test/kiqside_test.exs
