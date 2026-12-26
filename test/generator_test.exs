defmodule GeneratorTest do
  use ExUnit.Case
  alias Mix.Tasks.Kiqside.Gen.Worker

  test "invalid task arguments fail without starting checks or writing files" do
    assert_raise Mix.Error, fn -> Worker.run([]) end
    assert_raise Mix.Error, fn -> Kiqside.CLI.run("gen.workflow", ["../unsafe"]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.Kiqside.Ci.run(["--unknown"]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.Kiqside.Import.run([]) end
  end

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
