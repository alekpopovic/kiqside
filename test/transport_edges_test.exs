defmodule TransportEdgesTest do
  use ExUnit.Case
  alias Kiqside.{Config, Flow, Job, Tenant}
  alias Kiqside.Storage.{Adapter, Breaker, Cluster, Redis}

  defmodule Worker do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  defmodule LostResponse do
    def children, do: []

    def command(cmd) do
      case Redis.command(cmd) do
        {:ok, 1} = ok ->
          if Process.delete(:lose_next_reply), do: {:error, :disconnected}, else: ok

        other ->
          other
      end
    end
  end

  test "a committed flow is recovered when its acknowledgement is lost" do
    Tenant.bind("uncertain")
    Application.put_env(:kiqside, :adapter, LostResponse)
    on_exit(fn -> Application.delete_env(:kiqside, :adapter) end)
    Process.put(:lose_next_reply, true)
    assert {:ok, %{"id" => id}} = Flow.start([{"task", Worker, [], []}])
    refute Process.get(:lose_next_reply)
    assert {:ok, [^id]} = Flow.list()
    assert {:ok, %{queues: [%{size: 1} | _]}} = Kiqside.stats()
  end

  test "cluster redirects are limited and never leave configured endpoints" do
    url = Config.url()
    uri = URI.parse(url)
    endpoint = "#{uri.host}:#{uri.port || 6379}"
    Application.put_env(:kiqside, :cluster_urls, [url])
    on_exit(fn -> Application.delete_env(:kiqside, :cluster_urls) end)
    for spec <- Cluster.children(), do: start_supervised!(spec)

    for kind <- ~w(MOVED ASK) do
      assert {:error, :unknown_cluster_endpoint} = response(kind, "unlisted:1")
    end

    assert {:error, :too_many_redirects} = response("MOVED", endpoint)
    assert {:error, :ask_failed} = response("ASK", endpoint)
  end

  defp response(kind, endpoint),
    do: Cluster.command(["EVAL", "return redis.error_reply(ARGV[1])", 0, "#{kind} 1 #{endpoint}"])

  test "when all connections are cooling down commands fail quickly and recover" do
    until = System.monotonic_time(:millisecond) + 5000

    try do
      for i <- 1..4, do: :ets.insert(Breaker, {i, 10, until})
      assert {:error, :circuit_open} = Redis.command(["PING"])
      assert %{active: [], redis_bytes: nil} = Kiqside.Insights.snapshot()
      assert {:snooze, 5} = Kiqside.Executor.run(Job.new(Worker, [], depends_on: ["missing"]))
      assert {:error, _} = Kiqside.ClusterControl.drain(10)
      :ets.delete(Breaker, 4)
      assert {:ok, "PONG"} = Redis.command(["PING"])
    after
      for i <- 1..4, do: :ets.delete(Breaker, i)
    end
  end

  test "monitoring keeps IDs from active jobs without leaking arguments" do
    Tenant.bind("active-probe")
    {:ok, j} = Worker.enqueue(["private"])
    {:ok, t, _} = Kiqside.Storage.backend().reserve(["default"])
    assert %{active: [row]} = Kiqside.Insights.snapshot()
    assert row["id"] == j.id
    refute row["args"]
    assert {:ok, 1} = Kiqside.Storage.backend().finish(t, :ok, 2)
    assert {:ok, _} = Adapter.command(["LPUSH", Config.key("dead") | List.duplicate("{}", 101)])
    assert {:error, :not_found} = Kiqside.retry_dead("missing")
  end

  test "a worker process removes malformed payloads and reports the quarantine" do
    Tenant.bind("malformed")
    assert {:ok, 1} = Adapter.command(["LPUSH", Config.key("queue:default"), "malformed"])
    start_supervised!({Kiqside.Processor, {"malformed", ["default"]}})

    assert Enum.any?(1..100, fn _ ->
             Process.sleep(15)
             match?({:ok, [_]}, Kiqside.Quarantine.list())
           end)
  end
end
