defmodule PortableOperationsTest do
  use ExUnit.Case
  alias Kiqside.{Archiver, CLI, Flow, History, Insights, Inventory, Metrics, Nodes}
  alias Kiqside.Storage.{ETS, Index, Listener, Meta, Postgres, State}

  defmodule Worker do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  defmodule Repo do
    use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
  end

  setup do
    settings = [Repo, :testing, :storage, :repo, :queues, :storage_only, :max_pending, :namespace]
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

  test "manual apps do not start processors or metrics owners" do
    Application.put_env(:kiqside, :testing, :manual)
    {:ok, _} = Application.ensure_all_started(:kiqside)
    assert [] = Supervisor.which_children(Kiqside.ApplicationSupervisor)
    assert :ok = Kiqside.Distributions.increment("expired_leases", "all", 1)
    assert :ok = Kiqside.Distributions.observe(:start, Kiqside.Job.new(Worker, []), %{})
  end

  test "bounded promotion, stale renewal and corrupt transfers on ETS" do
    state = State.empty()
    idx = state["ready"]

    for i <- 1..102 do
      Index.insert(
        idx,
        %{"id" => to_string(i), "q" => "default", "at" => 100, "raw" => "bad"},
        :back
      )
    end

    assert 100 = Index.promote(idx, 101)
    assert 2 = Index.promote(idx, 101)
    assert {{:error, _}, _} = State.run(state, {:move, "2", "default", :front}, 101)

    Index.insert(
      idx,
      %{
        "id" => "hold",
        "q" => "default",
        "at" => 0,
        "waiting" => ["lost"],
        "raw" => "bad"
      },
      :back
    )

    assert {{:ok, 0}, _} = State.run(state, {:move, "hold", "default", :front}, 101)
    assert {{:ok, 0}, _} = State.run(state, {:renew, "lost"}, 101)
    assert {{:ok, 0}, _} = State.run(state, {:finish, "lost", :ok, 0}, 101)
  end

  test "a missing postgres repo degrades inspection without crashing the caller" do
    Application.put_env(:kiqside, :storage, Postgres)
    Application.put_env(:kiqside, :repo, Repo)
    assert {:error, :repo_unavailable} = Postgres.stats()
    assert %{active: [], audit: []} = Insights.snapshot()
    Process.register(self(), __MODULE__)
    assert {:noreply, [repo: __MODULE__], 2000} = Listener.handle_info(:timeout, repo: __MODULE__)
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
      Application.put_env(:kiqside, Repo, url: System.fetch_env!("KIQ_TEST_PG"))
      start_supervised!({Repo, log: false})
      assert {:ok, :initialized} = CLI.execute("migrate", [])
      assert ExUnit.CaptureIO.capture_io(fn -> CLI.run("migrate", []) end) =~ "initialized"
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
    assert {:ok, [first, second]} = Inventory.list(:ready)
    assert [first["id"], second["id"]] == [a.id, b.id]
    refute Map.has_key?(first, "args")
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
    assert {:ok, []} = Inventory.list(:dead)
    assert {:ok, [], nil} = Inventory.dead_page(nil)
    assert {:ok, future} = Worker.enqueue_in(["payload"], 600)
    assert {:ok, [item]} = Inventory.list(:scheduled)
    assert item["id"] == future.id
    refute Map.has_key?(item, "args")
    assert {:ok, 1} = Kiqside.cancel(future.id)
    Kiqside.Tenant.bind("archive-portable")
    assert {:ok, %{"id" => id}} = Flow.start([{"portable", Worker, [], []}])
    {:ok, j} = Flow.step_id(id, "portable")
    assert {:ok, 0} = Kiqside.move("unknown", "default", :front)
    assert {:ok, 1} = Kiqside.move(j, "default", :front)
    assert {:ok, token, _} = backend.reserve(["default"])
    assert {:ok, _} = Kiqside.Checkpoint.pause(j)
    assert {:ok, _} = Kiqside.Checkpoint.resume(j)
    assert {:ok, _} = Kiqside.Checkpoint.cancel(j)
    assert {:ok, 1} = Meta.update("redrive:" <> j, nil, fn _ -> {:ok, 1} end)
    assert {:ok, 1} = Meta.update("cursor:" <> j, nil, fn _ -> {:ok, 1} end)
    assert {:ok, 1} = backend.finish(token, :ok, 0)
    for key <- ~w(cursor: redrive: pause:), do: assert({:ok, nil} = Meta.fetch(key <> j))
    assert :ok = Archiver.archive(id)
    assert [%{"id" => ^j}] = Enum.to_list(Archiver.search("portable"))
    assert {:error, :conflict} = backend.commit([], [{"flow:" <> id, nil, "{}"}])
  end
end
