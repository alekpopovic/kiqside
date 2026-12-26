defmodule UpgradeV6Test do
  use ExUnit.Case
  import ExUnit.CaptureIO
  alias Kiqside.{Archiver, Config, Cron, Distributions, Flow, Job, Runtime, Tenant}
  alias Kiqside.Storage.{Adapter, Meta, RedisBackend}
  alias Mix.Tasks.Kiqside.{Console, Migrate}

  defmodule Work do
    use Kiqside.Worker
    def perform(["kill"]), do: Process.exit(self(), :kill)
    def perform(["retry"]), do: {:error, :retry}
    def perform(_), do: :ok
    def on_retry(job, _), do: send(UpgradeV6Test, {:retried, job.id})
  end

  test "legacy Redis envelope survives offline tenant migration and subsequent reruns" do
    old = System.get_env("KIQSIDE_TENANT")
    saved = Application.get_env(:kiqside, :storage_only)

    on_exit(fn ->
      if old, do: System.put_env("KIQSIDE_TENANT", old), else: System.delete_env("KIQSIDE_TENANT")

      if is_nil(saved),
        do: Application.delete_env(:kiqside, :storage_only),
        else: Application.put_env(:kiqside, :storage_only, saved)

      Tenant.run("west", fn -> Kiqside.resume(:emails) end)
    end)

    Tenant.bind("west")
    Kiqside.pause(:emails)
    System.put_env("KIQSIDE_TENANT", "west")
    j = Job.new(Work, [], queue: :emails)

    raw =
      j
      |> Map.from_struct()
      |> Map.drop([:version, :enqueued_ms, :await, :error_category])
      |> Jason.encode!()

    assert {:ok, _} = Adapter.command(["LPUSH", Config.key("queue:emails"), raw])

    for _ <- 1..2 do
      assert capture_io(fn -> Migrate.run([]) end) =~ "queue:emails"
      assert {:ok, job} = Kiqside.pending(j.id)
      assert job.id == j.id
    end

    assert capture_io("stats\n", fn -> Console.run([]) end) =~ "queues"
    assert {:ok, 1} = Kiqside.cancel(j.id)
  end

  test "legacy definitions with expired results stay unresolved and cannot be archived" do
    Tenant.bind("old-graph")
    {:ok, %{"id" => id}} = Flow.start([{"a", Work, [], []}])
    {:ok, j} = Flow.step_id(id, "a")
    {:ok, t, _} = RedisBackend.reserve(["default"])
    assert :busy = Archiver.audit(0)
    assert {:ok, 1} = RedisBackend.finish(t, :ok, 0)
    assert {:ok, 1} = Adapter.command(["DEL", Config.key("result:" <> j)])

    assert {:ok, _} =
             Meta.update("flow:" <> id, nil, fn f ->
               {:ok, Map.drop(f, ~w(submitted_at request))}
             end)

    assert {:ok, [^j]} = Archiver.reconcile(id)
    assert 0 = Archiver.sweep(0)
    assert {:error, :not_ready} = Archiver.archive(id)
    assert {:ok, %{queues: [%{size: 0} | _]}} = Kiqside.stats()
  end

  test "unconfirmed worker exits become dead and retries invoke the worker hook" do
    Process.register(self(), __MODULE__)
    {:ok, j} = Work.enqueue(["kill"], max_retries: 0)
    {:ok, r} = Work.enqueue(["retry"], max_retries: 1)
    assert_receive {:retried, id}, 3000
    assert id == r.id

    assert Enum.any?(1..80, fn _ ->
             Process.sleep(20)
             RedisBackend.results([j.id]) == {:ok, ["dead"]}
           end)

    Kiqside.cancel(r.id)
    assert IO.iodata_to_binary(Distributions.render()) =~ "kiqside_retries_total"
  end

  test "cron slots reject duplicates and tenant queues stay independent" do
    Tenant.bind("cron-v6")
    parsed = Cron.parse({"* * * * *", Work, [], []})
    assert {:noreply, _, 5000} = Cron.handle_info(:timeout, [parsed, parsed])
    assert {:ok, 1} = Runtime.create_queue("private", 1)
    assert {:error, :not_found} = Flow.signal("absent", "go")
    assert :ok = Config.validate!()
    assert {:error, :invalid_queue} = Runtime.create_queue("private", 1)
    assert {:error, :dedicated_queue_required} = Runtime.set_capacity("absent", 0)
    assert {:error, :unavailable} = Kiqside.health()
  end
end
