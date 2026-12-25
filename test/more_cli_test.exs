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

  @tag :tmp_dir
  test "saga generator", %{tmp_dir: dir} do
    task = Module.concat([Mix.Tasks, Kiqside, Gen, Saga])

    File.cd!(dir, fn ->
      task.run(["Demo.Saga"])
      Code.string_to_quoted!(File.read!("lib/demo/saga.ex"))
      assert_raise Mix.Error, fn -> task.run(["../bad"]) end
    end)
  end

  @tag :tmp_dir
  test "middleware generator", %{tmp_dir: dir} do
    task = Module.concat([Mix.Tasks, Kiqside, Gen, Middleware])

    File.cd!(dir, fn ->
      task.run(["Demo.Middleware"])
      Code.string_to_quoted!(File.read!("lib/demo/middleware.ex"))
      assert_raise Mix.Error, fn -> task.run(["../bad"]) end
    end)
  end
end
