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
end
