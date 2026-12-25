defmodule MoreCliTest do
  use ExUnit.Case
  alias Mix.Tasks.Kiqside.Gen.Migration
  @tag :tmp_dir
  test "migration parses", %{tmp_dir: dir} do
    File.cd!(dir, fn ->
      Migration.run([])
      [file] = Path.wildcard("priv/repo/migrations/*.exs")
      Code.string_to_quoted!(File.read!(file))
    end)
  end
end
