defmodule ReliabilityTest do
  use ExUnit.Case
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  alias Kiqside.Storage.Cluster
  alias Kiqside.Storage.Redis

  test "cluster transport addresses configured nodes and returns ordinary Redis errors" do
    Application.put_env(:kiqside, :cluster_urls, [Config.url()])
    on_exit(fn -> Application.delete_env(:kiqside, :cluster_urls) end)
    assert :ok = Config.validate!()
    for spec <- Cluster.children(), do: start_supervised!(spec)
    assert {:ok, "PONG"} = Cluster.command(["PING"])
    assert {:error, %Redix.Error{}} = Cluster.command(["GET"])
  end

  test "configuration rejects invalid extensions" do
    for {key, value} <- [
          middleware: [String],
          retry_strategy: String,
          testing: :bad,
          storage_only: "no"
        ] do
      try do
        Application.put_env(:kiqside, key, value)
        assert_raise ArgumentError, fn -> Config.validate!() end
      after
        Application.delete_env(:kiqside, key)
      end
    end
  end

  defmodule Paused do
    use Kiqside.Worker

    def perform(_) do
      send(ReliabilityTest, {:running, self()})

      receive do
        :release -> :ok
      end
    end
  end

  test "a live owner renews before expiry and stops after ACK" do
    Process.register(self(), __MODULE__)
    raw = Jason.encode!(Kiqside.Job.new(Paused, [], timeout: 30_000))
    Redis.command(["LPUSH", Config.key("queue:long"), raw])
    pid = start_supervised!({Kiqside.Processor, ["long"]})
    assert_receive {:running, task}, 1500
    %{active: %{token: token}} = :sys.get_state(pid)
    key = Config.key("expires")
    {:ok, before} = Adapter.command(["ZSCORE", key, token])
    Process.sleep(5500)
    {:ok, renewed} = Adapter.command(["ZSCORE", key, token])
    assert String.to_integer(renewed) > String.to_integer(before)
    send(task, :release)

    assert Enum.any?(1..50, fn _ ->
             Process.sleep(20)
             Adapter.command(["ZSCORE", key, token]) == {:ok, nil}
           end)
  end

  test "invalid custom retry strategy falls back to exponential delay" do
    Application.put_env(:kiqside, :retry_strategy, String)
    on_exit(fn -> Application.delete_env(:kiqside, :retry_strategy) end)

    assert {:schedule, %{retry_count: 1}} =
             Kiqside.Retry.outcome(Kiqside.Job.new(Paused, []), {:error, :busy})
  end

  defmodule LostAck do
    @behaviour Kiqside.Storage.Adapter
    def children, do: []

    def command([op, _, 5, _, _, _, _, _, token, "ack" | _]) when op in ["EVAL", "EVALSHA"] do
      send(ReliabilityTest, {:lost, token})
      {:error, :timeout}
    end

    def command(cmd), do: Redis.command(cmd)
  end

  test "lost completion after worker side effects is safely replayed" do
    Process.register(self(), __MODULE__)
    on_exit(fn -> Application.delete_env(:kiqside, :adapter) end)
    {:ok, job} = Paused.enqueue([])
    assert_receive {:running, first}, 1500
    Application.put_env(:kiqside, :adapter, LostAck)
    send(first, :release)
    assert_receive {:lost, token}, 1500
    Application.delete_env(:kiqside, :adapter)
    Redis.command(["ZADD", Config.key("expires"), 0, token])
    Kiqside.Recovery.recover()
    assert_receive {:running, second}, 1500
    refute first == second
    send(second, :release)

    assert Enum.any?(1..80, fn _ ->
             Process.sleep(20)
             Redis.command(["GET", Config.key("result:#{job.id}")]) == {:ok, "ack"}
           end)
  end
end
