defmodule PortableOperationsTest do
  use ExUnit.Case
  alias Kiqside.{Archiver, CLI, Flow, History, Insights, Metrics, Nodes}
  alias Kiqside.Storage.{ETS, Meta, Postgres}

  defmodule Worker do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  defmodule Repo do
    use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
  end

  setup do
    settings = [:storage, :repo, :queues, :storage_only, :max_pending, :namespace]
    saved = Map.take(Map.new(Application.get_all_env(:kiqside)), settings)
    :ok = Application.stop(:kiqside)

    on_exit(fn ->
      Application.stop(:kiqside)
      for k <- settings, do: Application.delete_env(:kiqside, k)
      for {k, v} <- saved, do: Application.put_env(:kiqside, k, v)
      {:ok, _} = Application.ensure_all_started(:kiqside)
    end)

    Application.put_env(:kiqside, :namespace, "portable-#{System.system_time()}")
    Application.put_env(:kiqside, :storage_only, true)

    Application.put_env(:kiqside, :queues,
      default: [concurrency: 1, global_limit: 1, rate_limit: {1, :minute}]
    )

    Application.put_env(:kiqside, :max_pending, 2)
    :ok
  end

  test "ETS diagnostics and capacity" do
    Application.put_env(:kiqside, :storage, ETS)
    {:ok, _} = Application.ensure_all_started(:kiqside)
    assert :no_migration = CLI.execute("migrate", [])
    check_backend(ETS)
  end

  if System.get_env("KIQ_TEST_PG") do
    test "PostgreSQL diagnostics and capacity" do
      Application.put_env(:kiqside, :storage, Postgres)
      Application.put_env(:kiqside, :repo, Repo)
      start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), log: false})
      assert {:ok, :initialized} = CLI.execute("migrate", [])
      assert [_] = Postgres.children()
      check_backend(Postgres)
    end
  end

  defp check_backend(backend) do
    assert {:ok, "PONG"} = CLI.execute("doctor", [])
    assert {:ok, %{storage: :up}} = Kiqside.health()
    assert {:ok, []} = Nodes.list()
    assert [] = Enum.to_list(Meta.flow_keys())

    assert {:ok, _} =
             Meta.update("nodes", [], fn _ ->
               {:ok, [%{"at" => 0}, %{"at" => System.system_time(:second), "id" => "live"}]}
             end)

    assert {:ok, [%{"id" => "live"}]} = Nodes.list()
    assert {:ok, nil} = backend.reserve(["default"])
    assert {:ok, []} = History.list()
    assert {:ok, _} = Insights.audit("pause", "default", "ok", "test")
    assert {:ok, _} = Metrics.prometheus()
    assert {:ok, ["a"]} = Meta.update("key", [], fn _ -> {:ok, ["a"]} end)
    assert {:ok, ["b"]} = Meta.update("key", [], fn ["a"] -> {:ok, ["b"]} end)
    assert {:error, :conflict} = Meta.update("key", [], & &1, 0)
    assert {:error, :unknown_queue} = Kiqside.pause("unknown")
    assert {:error, :not_found} = Kiqside.cancel("unknown")
    assert {:error, :not_found} = Kiqside.pending("unknown")
    assert {:error, :not_found} = Kiqside.retry_dead("unknown")
    assert {:ok, nil} = backend.value("unknown")
    assert {:ok, [a, b]} = Worker.enqueue_bulk([["private"], ["more"]])
    assert {:error, :overloaded} = Worker.enqueue([])
    assert {:error, {:submission, id, :overloaded}} = Kiqside.Flow.start([{"x", Worker, [], []}])
    assert {:error, :not_found} = Kiqside.Flow.get(id)
    assert {:ok, []} = Kiqside.Flow.list()
    assert {:ok, t, _} = backend.reserve(["default"])
    assert {:ok, nil} = backend.reserve(["default"])
    assert %{active: [active], audit: [_]} = Insights.snapshot()
    assert active["id"] == a.id
    refute Map.has_key?(active, "args")
    assert {:ok, 1} = backend.finish(t, {:value, "output"}, 10)
    assert {:ok, "output"} = backend.value(a.id)
    assert {:ok, nil} = backend.reserve(["default"])
    assert {:ok, 1} = Kiqside.cancel(b.id)
    assert [] = CLI.execute("dead", [])
    Kiqside.Tenant.bind("archive-portable")
    assert {:ok, %{"id" => id}} = Flow.start([{"portable", Worker, [], []}])
    {:ok, j} = Flow.step_id(id, "portable")
    assert {:ok, 0} = Kiqside.move("unknown", "default", :front)
    assert {:ok, 1} = Kiqside.move(j, "default", :front)
    assert {:ok, token, _} = backend.reserve(["default"])
    assert {:ok, 1} = Meta.update("cursor:" <> j, nil, fn _ -> {:ok, 1} end)
    assert {:ok, 1} = backend.finish(token, :ok, 0)
    assert {:ok, nil} = Meta.fetch("cursor:" <> j)
    assert :ok = Archiver.archive(id)
    assert [%{"id" => ^j}] = Enum.to_list(Archiver.search("portable"))
    assert {:error, :conflict} = backend.commit([], [{"flow:" <> id, nil, "{}"}])
  end
end
