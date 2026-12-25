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
end
