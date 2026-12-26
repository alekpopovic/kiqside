defmodule ProcessorTest do
  use ExUnit.Case
  alias Kiqside.Config
  alias Kiqside.Storage.Redis

  defmodule Slow do
    use Kiqside.Worker

    def perform([ms]) do
      send(ProcessorTest, :started)
      Process.sleep(ms)
      send(ProcessorTest, :done)
      :ok
    end
  end

  test "a processor drains running work on shutdown" do
    Process.register(self(), __MODULE__)
    job = Kiqside.Job.new(Slow, [100])
    Redis.command(["LPUSH", Config.key("queue:drain"), Jason.encode!(job)])
    pid = start_supervised!({Kiqside.Processor, ["drain"]})
    assert_receive :started, 1000
    GenServer.stop(pid, :normal)
    assert_received :done
  end

  test "old heads alternate with regular polls only in the same tenant and pool" do
    Application.put_env(:kiqside, :starvation_seconds, 30)
    on_exit(fn -> Application.delete_env(:kiqside, :starvation_seconds) end)
    Kiqside.Tenant.bind("oldest-test")
    {:ok, _, _} = Kiqside.Policy.init("oldest-test")

    Kiqside.Policy.tick(
      [
        %{name: "paused", size: 2, head_age: 120, paused: true},
        %{name: "other", size: 3, head_age: 80, paused: false},
        %{name: "slow", size: 2, head_age: 45, paused: false},
        %{name: "fast", size: 2, head_age: 12, paused: false}
      ],
      MapSet.new()
    )

    assert Kiqside.Policy.oldest(~w(paused fast)) == nil
    assert Kiqside.Processor.order(~w(fast slow), 20) == ~w(slow fast)
    assert Kiqside.Processor.order(~w(fast slow), 20) == ~w(fast slow)
    Kiqside.Tenant.bind(nil)
    assert Kiqside.Policy.oldest(~w(fast slow)) == nil
  end

  test "timeout kills slow work" do
    Process.register(self(), __MODULE__)
    Slow.enqueue([200], timeout: 30, max_retries: 0)
    assert_receive :started, 1000
    refute_receive :done, 300
  end

  test "retry, snooze and discard retain useful failure state" do
    job = Kiqside.Job.new(Slow, [], max_retries: 1)
    assert {:schedule, %{retry_count: 0}} = Kiqside.Retry.outcome(job, {:snooze, 10})

    assert {:schedule, %{retry_count: 1, last_error: ":timeout"} = failed} =
             Kiqside.Retry.outcome(job, {:error, :timeout})

    assert {:dead, _} = Kiqside.Retry.outcome(failed, {:retry, 1})
    assert {:dead, _} = Kiqside.Retry.outcome(job, {:discard, :bad_data})
  end

  test "dead work is replayed at most once per manual transition" do
    Process.register(self(), __MODULE__)
    job = Kiqside.Job.new(Slow, [1])
    Redis.command(["LPUSH", Config.key("dead"), Jason.encode!(job)])
    assert {:ok, 1} = Kiqside.retry_dead(job.id)
    assert {:error, :not_found} = Kiqside.retry_dead(job.id)
    assert_receive :done, 1000
  end

  test "a killed processor leaves recoverable work and its linked task stops" do
    Process.register(self(), __MODULE__)
    job = Kiqside.Job.new(Slow, [250], timeout: 1000)
    Redis.command(["LPUSH", Config.key("queue:interrupted"), Jason.encode!(job)])
    pid = start_supervised!({Kiqside.Processor, ["interrupted"]})
    assert_receive :started, 1000
    %{active: %{token: token, task: task}} = :sys.get_state(pid)
    ref = Process.monitor(task.pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, _, _}, 1000
    assert {:ok, 1} = Redis.command(["HEXISTS", Config.key("active"), token])
    Redis.command(["ZADD", Config.key("expires"), 0, token])
    Kiqside.Recovery.recover()
    assert_receive :started, 1000
    assert_receive :done, 1000
  end

  test "idle polling backs off" do
    pid = start_supervised!({Kiqside.Processor, ["quiet"]})
    Process.sleep(150)
    assert :sys.get_state(pid).idle > 25
  end
end
