defmodule OperatorToolsTest do
  use ExUnit.Case
  alias Mix.Tasks.Kiqside.{Console, Setup}
  alias Mix.Tasks.Kiqside.Gen.Phoenix
  import ExUnit.CaptureIO
  @tag :tmp_dir
  test "generate valid config and authenticated routes", %{tmp_dir: dir} do
    File.cd!(dir, fn ->
      for {input, match} <- [
            {"\n\n", "REDIS_URL"},
            {"ets\n7\n", "ETS"},
            {"postgres\nDemo.Repo\n3\n", "Demo.Repo"}
          ] do
        capture_io(input, fn -> Setup.run([]) end)
        raw = File.read!("config/kiqside.exs")
        assert raw =~ match
        Code.string_to_quoted!(raw)
        File.rm!("config/kiqside.exs")
      end

      assert_raise Mix.Error, fn -> Phoenix.run(["bad!"]) end
      Phoenix.run(["DemoWeb.Auth"])
      Code.string_to_quoted!(File.read!("lib/kiqside_routes.ex"))
    end)
  end

  test "console rejects unknown commands and exits cleanly" do
    capture_io(:stderr, fn ->
      assert capture_io("bad\ncancel missing\nn\nquit\n", fn -> Console.run([]) end) =~ "Confirm"
    end)
  end
end

defmodule ImportCommandTest do
  use ExUnit.Case
  alias Mix.Tasks.Kiqside.Import

  defmodule Work do
    use Kiqside.Worker
    def perform([]), do: :ok
  end

  @tag :tmp_dir
  test "invalid workers stop the validation pass and repeated imports use one workflow", %{
    tmp_dir: dir
  } do
    file = Path.join(dir, "jobs.jsonl")
    Application.put_env(:kiqside, :workers, [Work])

    on_exit(fn ->
      Application.delete_env(:kiqside, :workers)
      Application.delete_env(:kiqside, :storage_only)
    end)

    Kiqside.Tenant.bind("import-cli")
    row = Jason.encode!(%{id: "source-1", worker: inspect(Work), args: []})
    File.write!(file, row <> "\n{}\n")
    assert_raise Mix.Error, fn -> Import.run([file, "--apply"]) end
    assert {:ok, []} = Kiqside.Flow.list()
    File.write!(file, row)
    Import.run([file])
    for _ <- 1..2, do: Import.run([file, "--apply"])
    assert {:ok, [_]} = Kiqside.Flow.list()
  end
end
