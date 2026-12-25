defmodule KiqsideTest do
  use ExUnit.Case

  defmodule Probe do
    use Kiqside.Worker

    def perform([name]) do
      send(KiqsideTest, {:performed, name})
      :ok
    end
  end

  test "a module survives the Redis round trip" do
    Process.register(self(), __MODULE__)
    assert {:ok, _} = Probe.enqueue(["hello"])
    assert_receive {:performed, "hello"}, 7000
  end

  test "nested arguments keep string keys" do
    job = Kiqside.Job.new(Probe, [%{"external" => 1}])
    assert {:ok, %{args: [%{"external" => 1}]}} = Kiqside.Job.decode(Jason.encode!(job))
    assert {:error, _} = Kiqside.Job.decode("[]")
  end

  test "reject invalid work before enqueue" do
    assert {:error, _} = Kiqside.enqueue(String, [])
    assert {:error, _} = Probe.enqueue([], timeout: -1)
    assert {:error, _} = Probe.enqueue([self()])
    assert {:error, _} = Probe.enqueue_in([], -1)
  end

  test "queue configuration" do
    assert {:error, _} = Probe.enqueue([], queue: :missing)
    assert {:ok, %{queue: "emails"}} = Kiqside.Job.build(Probe, [], queue: :emails)
  end

  test "scheduled jobs wait for their deadline" do
    Process.register(self(), __MODULE__)
    assert {:ok, _} = Probe.enqueue_in(["later"], 1)
    refute_receive {:performed, "later"}, 500
    assert_receive {:performed, "later"}, 2000
  end

  test "telemetry excludes arguments" do
    id = make_ref()
    :telemetry.attach(id, [:kiqside, :job, :stop], &__MODULE__.handle_event/4, self())
    on_exit(fn -> :telemetry.detach(id) end)
    Process.register(self(), __MODULE__)
    {:ok, %{id: job_id}} = Probe.enqueue(["private"])
    assert_receive {%{duration: _}, %{id: ^job_id} = meta}, 1000
    refute Map.has_key?(meta, :args)
  end

  def handle_event(_, m, meta, pid), do: send(pid, {m, meta})

  test "concurrent producers submit only one copy within uniqueness window" do
    Process.register(self(), __MODULE__)

    results =
      1..10
      |> Task.async_stream(fn _ -> Probe.enqueue(["unique"], unique_for: 30) end)
      |> Enum.map(&elem(&1, 1))

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :duplicate})) == 9
    assert_receive {:performed, "unique"}, 1000
  end

  test "cron runs once per matching UTC minute across schedulers" do
    Process.register(self(), __MODULE__)
    entry = Kiqside.Cron.parse({"0 12 * * *", Probe, ["cron"], []})
    assert {:ok, _} = Kiqside.Cron.tick(entry, ~U[2026-01-01 12:00:03Z])
    assert {:error, :duplicate} = Kiqside.Cron.tick(entry, ~U[2026-01-01 12:00:59Z])
    assert nil == Kiqside.Cron.tick(entry, ~U[2026-01-01 12:01:00Z])
    assert_receive {:performed, "cron"}, 1000
  end

  test "bulk validates before inserting and preserves FIFO" do
    Process.register(self(), __MODULE__)
    assert {:error, _} = Probe.enqueue_bulk([["bad"], :invalid])
    assert {:ok, [_, _]} = Probe.enqueue_bulk([[1], [2]], queue: :emails)
    assert_receive {:performed, 1}, 1000
    assert_receive {:performed, 2}, 1000
    refute_received {:performed, "bad"}
  end

  test "paused queues retain jobs and expose their depth" do
    Process.register(self(), __MODULE__)
    on_exit(fn -> Kiqside.resume(:emails) end)
    assert {:ok, 1} = Kiqside.pause(:emails)
    Probe.enqueue(["paused"], queue: :emails)
    refute_receive {:performed, "paused"}, 200
    assert {:ok, %{queues: [_, %{paused: true, size: 1}]}} = Kiqside.stats()
    assert {:ok, 1} = Kiqside.resume(:emails)
    assert_receive {:performed, "paused"}, 1000
  end

  test "cancel only touches pending work" do
    {:ok, job} = Probe.enqueue_in(["cancel"], 60)
    assert {:ok, 1} = Kiqside.cancel(job.id)
    assert {:error, :not_found} = Kiqside.cancel(job.id)
  end

  test "dependent job waits for successful ACK" do
    Process.register(self(), __MODULE__)
    {:ok, parent} = Probe.enqueue_in(["parent"], 1)
    {:ok, _} = Probe.enqueue(["child"], depends_on: [parent.id])
    refute_receive {:performed, "child"}, 300
    assert_receive {:performed, "parent"}, 2000
    assert_receive {:performed, "child"}, 2500
  end

  test "batch includes a continuation waiting for every member" do
    Process.register(self(), __MODULE__)
    assert {:ok, [a, b, c]} = Kiqside.enqueue_batch(Probe, [[1], [2]], {Probe, ["done"]})
    assert Enum.sort(c.depends_on) == Enum.sort([a.id, b.id])
    assert_receive {:performed, "done"}, 2500
    assert_received {:performed, 1}
    assert_received {:performed, 2}
  end

  test "absolute scheduling and priority routing" do
    assert {:ok, job} =
             Probe.enqueue_at([], DateTime.add(DateTime.utc_now(), 60), priority: :emails)

    assert job.queue == "emails"
    assert {:ok, 1} = Kiqside.cancel(job.id)
  end

  defmodule Offline do
    @behaviour Kiqside.Storage.Adapter
    def children, do: []
    def command(_), do: {:error, :offline}
  end

  test "storage errors propagate without reporting a successful submission" do
    Application.put_env(:kiqside, :adapter, Offline)
    on_exit(fn -> Application.delete_env(:kiqside, :adapter) end)
    assert {:error, :offline} = Probe.enqueue(["offline"])
    assert {:error, :offline} = Kiqside.stats()
  end
end
