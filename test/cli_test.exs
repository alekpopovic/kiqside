defmodule CLITest do
  use ExUnit.Case
  alias Kiqside.CLI
  alias Mix.Tasks.Kiqside.Gen.Workflow
  alias Mix.Tasks.Kiqside.Install
  @tag :tmp_dir
  test "setup generators", %{tmp_dir: dir} do
    File.cd!(dir, fn ->
      Install.run([])
      Workflow.run(["Demo.Flow"])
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

defmodule OperationalTasksTest do
  use ExUnit.Case
  import ExUnit.CaptureIO

  setup do
    previous = Application.get_env(:kiqside, :storage_only)

    on_exit(fn ->
      if is_nil(previous),
        do: Application.delete_env(:kiqside, :storage_only),
        else: Application.put_env(:kiqside, :storage_only, previous)
    end)

    :ok
  end

  defp command(name, args) do
    task = Module.concat([Mix.Tasks, Kiqside, name])
    capture_io(fn -> task.run(args) end)
  end

  test "operator tasks render live data and expose raw Prometheus text" do
    for task <-
          ~w(Benchmark Config Stats Dead Doctor Health Jobs Profile Queues Workers Workflows) do
      assert command(task, []) != ""
    end

    assert command("Metrics", []) =~ "\nkiqside_scheduled "
    assert_raise Mix.Error, fn -> command("Cancel", ["unknown"]) end
    assert_raise Mix.Error, fn -> command("Retry", ["unknown"]) end

    try do
      assert command("Pause", ["emails"]) =~ "1"
    after
      command("Resume", ["emails"])
    end

    assert_raise Mix.Error, fn -> command("Workflows", ["unknown"]) end
  end

  if System.get_env("KIQ_TEST_PG") do
    defmodule Repo do
      use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
    end

    test "operator tasks use the configured outbox repo" do
      start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), log: false})
      Application.put_env(:kiqside, :outbox_repo, Repo)
      on_exit(fn -> Application.delete_env(:kiqside, :outbox_repo) end)
      :ok = Kiqside.Outbox.upgrade(Repo)
      assert command("Outbox", []) =~ "["
      assert command("Cleanup", []) =~ ~r/\d/
    end
  end
end
