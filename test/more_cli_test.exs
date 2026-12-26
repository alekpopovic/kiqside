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

  test "operational tasks only expose safe settings" do
    for cmd <- ~w(workflows metrics health profile),
        do: assert({:ok, _} = Kiqside.CLI.execute(cmd, []))

    assert %{active: _} = Kiqside.CLI.execute("workers", [])
    refute inspect(Kiqside.CLI.execute("config", [])) =~ "redis://"
  end
end

defmodule OperatorCommandsTest do
  use ExUnit.Case
  alias Kiqside.CLI

  defmodule Worker do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  @tag :tmp_dir
  test "read-only inspection redacts arguments and export is explicit and private", %{
    tmp_dir: dir
  } do
    Kiqside.Tenant.bind("tools")
    assert {:ok, job} = Worker.enqueue(["sensitive"])
    assert {:ok, %{local_beam_bytes: n}} = CLI.execute("doctor", ["--full"])
    assert n > 0
    assert {:ok, %{nodes: _}} = CLI.execute("top", [])
    assert {:ok, %{pending: %{id: _}} = record} = CLI.execute("inspect", [job.id])
    refute inspect(record) =~ "sensitive"
    path = Path.join(dir, "sample")
    assert {:ok, 1} = CLI.execute("export", [path, "--include-args", job.id])
    assert {:error, :eexist} = CLI.execute("export", [path, "--include-args", job.id])
    assert %{"args" => ["sensitive"]} = Jason.decode!(File.read!(path))
    assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600
    assert_raise Mix.Error, fn -> CLI.execute("export", [path, "--include-args", "missing"]) end
    assert {:error, :not_found} = CLI.execute("replay", ["missing"])

    File.cd!(dir, fn ->
      CLI.run("gen.plugin", ["Demo.Plugin"])
      Code.string_to_quoted!(File.read!("lib/demo/plugin.ex"))
    end)
  end
end
