defmodule GeneratorTest do
  use ExUnit.Case
  alias Mix.Tasks.Kiqside.Gen.Worker
  @tag :tmp_dir
  test "generator creates parsable worker and test", %{tmp_dir: dir} do
    File.cd!(dir, fn ->
      Worker.run(["Example.Work"])

      for path <- ["lib/example/work.ex", "test/example/work_test.exs"],
          do: Code.string_to_quoted!(File.read!(path))

      assert_raise Mix.Error, fn -> Worker.run(["../oops"]) end
    end)
  end
end
