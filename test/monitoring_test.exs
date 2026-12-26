defmodule MonitoringTest do
  use ExUnit.Case
  alias Kiqside.Storage.Adapter
  alias Kiqside.Storage.Redis

  test "local readiness requires Redis and processors" do
    assert {:ok, %{processors: 3, redis: :up}} = Kiqside.health()
  end

  test "history omits sensitive arguments" do
    alias Kiqside.Storage.Reservations
    raw = Jason.encode!(%{id: "entry", args: ["secret"]})
    Redis.command(["LPUSH", Kiqside.Config.key("queue:history"), raw])
    {:ok, t, _} = Reservations.reserve(["history"])
    Reservations.finish(t, :ok, 300)
    {:ok, rows} = Kiqside.History.list()
    assert Enum.any?(rows, fn row -> row["id"] == "entry" and row["duration_us"] == 300 end)
    refute inspect(rows) =~ "secret"
  end

  test "prometheus exposition" do
    assert {:ok, body} = Kiqside.Metrics.prometheus()
    assert body =~ "kiqside_jobs_total"
    assert body =~ "kiqside_pending"
  end

  test "trace middleware preserves worker return values" do
    job = Kiqside.Job.new(__MODULE__, [])
    assert {:error, :busy} = Kiqside.Tracing.call(job, fn _ -> {:error, :busy} end)
  end

  test "node registry includes processor count and expires dead nodes" do
    Kiqside.Nodes.publish("test")
    {:ok, nodes} = Kiqside.Nodes.list()
    assert Enum.any?(nodes, &(&1["id"] == "test" and &1["processors"] == 3))
    Adapter.command(["ZADD", Kiqside.Config.key("nodes"), 0, "test"])
    {:ok, nodes} = Kiqside.Nodes.list()
    refute Enum.any?(nodes, &(&1["id"] == "test"))
  end

  test "JSON log allowlist excludes private data" do
    job = Kiqside.Job.new(__MODULE__, ["secret"], metadata: %{token: "secret"})
    refute Jason.encode!(Kiqside.Logs.data(:start, job, %{})) =~ "secret"
  end

  test "workflow submission restores caller context even on failure" do
    previous = Kiqside.Tracing.inject()

    steps = [
      %{
        "raw" =>
          Jason.encode!(%{
            "trace_context" => %{
              "traceparent" => "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
            }
          })
      }
    ]

    assert {:error, :busy} =
             Kiqside.Tracing.workflow("id", "append", steps, fn -> {:error, :busy} end)

    assert_raise RuntimeError, fn ->
      Kiqside.Tracing.workflow("id", "child", steps, fn -> raise "test" end)
    end

    assert previous == Kiqside.Tracing.inject()
  end

  test "W3C propagation restores the caller context" do
    trace = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
    job = %{Kiqside.Job.new(__MODULE__, []) | trace_context: %{"traceparent" => trace}}
    before = Kiqside.Tracing.inject()
    assert :ok = Kiqside.Tracing.call(job, fn _ -> :ok end)
    assert before == Kiqside.Tracing.inject()
  end
end
