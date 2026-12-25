defmodule CLITest do
  use ExUnit.Case
  alias Kiqside.CLI
  @tag :tmp_dir
  test "setup generators", %{tmp_dir: dir} do
    File.cd!(dir, fn ->
      Mix.Tasks.Kiqside.Install.run([])
      Mix.Tasks.Kiqside.Gen.Workflow.run(["Demo.Flow"])
      for p <- ~w(config/kiqside.exs lib/demo/flow.ex), do: Code.string_to_quoted!(File.read!(p))
    end)
  end

  test "read-only diagnostics" do
    for cmd <- ~w(doctor stats queues jobs), do: assert({:ok, _} = CLI.execute(cmd, []))
    assert is_list(CLI.execute("dead", []))
    assert %{99 => _} = CLI.execute("benchmark", [])
    assert_raise Mix.Error, fn -> CLI.execute("retry", []) end
  end
end
