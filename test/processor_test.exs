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
end
