defmodule GroupTest do
  use ExUnit.Case
  alias Kiqside.{Checkpoint, Group, Job}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "rank preserves ties and tags a batch within one tenant" do
    Kiqside.Tenant.bind("group")

    assert {:ok, [a, b, c]} =
             Group.enqueue("default", "team", [{4, Work, [1]}, {1, Work, [2]}, {1, Work, [3]}])

    assert [a.args, b.args, c.args] == [[2], [3], [1]]
    assert a.metadata["group"] == "team"
    assert {:error, :invalid_group} = Group.enqueue("default", "team", [])
    assert {:error, _} = Group.enqueue("unknown", "team", [{1, Work, []}])
    assert {:error, :invalid_group} = Group.enqueue("default", "team", [{20, Work, []}])
  end

  test "cooperative pause saves progress before releasing work" do
    Kiqside.Tenant.bind("yield")
    j = Job.new(Work, [])
    Process.put(:kiqside_running, j)
    Process.put(:kiqside_fence, 1)
    assert {:ok, _} = Checkpoint.pause(j.id)
    assert {:snooze, 5} = Checkpoint.yield_at(2)
    assert {:ok, 2} = Checkpoint.read()
    assert {:ok, _} = Checkpoint.resume(j.id)
    assert :ok = Checkpoint.yield_at(3)
    assert {:ok, _} = Checkpoint.cancel(j.id)
    assert {:discard, :operator_cancelled} = Checkpoint.yield_at(4)
    assert {:error, :outside_worker} = Checkpoint.progress(10)
    assert {:error, :invalid_progress} = Checkpoint.progress(101)
    Process.put(:kiqside_owner, {self(), "lease"})
    assert :ok = Checkpoint.progress(51)
    assert_receive {:job_progress, "lease", 51}
  end

  test "controls coexist with legacy pauses and exceed the former shared limit" do
    Kiqside.Tenant.bind("many_controls")
    j = Job.new(Work, [])
    Process.put(:kiqside_running, j)
    Process.put(:kiqside_fence, 1)
    alias Kiqside.Storage.Meta
    {:ok, _} = Meta.update("paused_jobs", %{}, fn _ -> {:ok, %{j.id => true}} end)
    assert {:snooze, 5} = Checkpoint.yield_at(1)
    assert {:ok, _} = Checkpoint.resume(j.id)
    assert :ok = Checkpoint.yield_at(2)
    for i <- 1..1001, do: assert({:ok, true} = Checkpoint.pause("job#{i}"))
    assert {:ok, _} = Checkpoint.resume("job1001")
    assert {:ok, nil} = Meta.fetch("pause:job1001")
    assert {:error, :invalid_id} = Checkpoint.pause("")
  end

  test "ranked submissions share global bands across batches" do
    queues = Application.fetch_env!(:kiqside, :queues)
    Application.delete_env(:kiqside, :queues)
    on_exit(fn -> Application.put_env(:kiqside, :queues, queues) end)
    Kiqside.Tenant.bind("bands-#{System.system_time()}")
    assert {:ok, [slow]} = Group.enqueue_ranked("first", [{9, Work, []}])
    assert {:ok, [fast]} = Group.enqueue_ranked("second", [{0, Work, []}])
    assert [slow.queue, fast.queue] == ["low", "high"]
    assert {:ok, [first, second]} = Kiqside.Inventory.list(:ready)
    assert first["id"] == fast.id
    assert second["id"] == slow.id
  end

  test "static schedules validate zones and plugin children are supervised" do
    assert {:ok, _} = Kiqside.Cron.local_time(DateTime.utc_now(), timezone: "Etc/UTC")
    assert {:error, _} = Kiqside.Cron.local_time(DateTime.utc_now(), timezone: "Unknown/Nowhere")
    assert {:ok, _} = Supervisor.start_child(Kiqside.Plugins, {Agent, fn -> 42 end})
    assert :ok = Supervisor.terminate_child(Kiqside.Plugins, Agent)
    assert :ok = Supervisor.delete_child(Kiqside.Plugins, Agent)
  end

  test "shared warning depth is bounded" do
    Kiqside.Tenant.bind("depth")
    assert {:error, :invalid_depth} = Kiqside.Runtime.set_alert_depth(0)
    assert {:ok, 1} = Kiqside.Runtime.set_alert_depth(120)
    assert Kiqside.Runtime.get("alert_depth") == 120
  end
end
