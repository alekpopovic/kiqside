defmodule TransportTest do
  use ExUnit.Case
  alias Kiqside.Storage.{Adapter, Breaker, External, Redis}

  test "commands expose duration and status without payloads" do
    id = make_ref()
    :telemetry.attach(id, [:kiqside, :redis, :command], &__MODULE__.event/4, self())
    on_exit(fn -> :telemetry.detach(id) end)
    assert {:ok, "PONG"} = Adapter.command(["PING"])
    assert_receive {%{duration: _}, %{operation: "PING", status: :ok}}
    assert {:error, :disconnected} = Redis.command(["PING"], 999)
  end

  def event(_, m, meta, pid), do: send(pid, {m, meta})

  test "breaker isolates failing connections" do
    key = make_ref()
    for _ <- 1..5, do: Breaker.call(key, fn -> {:error, :timeout} end)
    assert {:error, :circuit_open} = Breaker.call(key, fn -> flunk() end)
    assert {:ok, "PONG"} = Adapter.command(["PING"])
  end

  test "script cache miss and subsequent cached execution" do
    script = "return ARGV[1] -- #{System.unique_integer()}"
    for _ <- 1..2, do: assert({:ok, "ready"} == Adapter.eval(script, [], ["ready"]))
  end

  test "reuse an external connection without owning its lifecycle" do
    pid = start_supervised!({Redix, Kiqside.Config.url()})
    Application.put_env(:kiqside, :connection, pid)
    on_exit(fn -> Application.delete_env(:kiqside, :connection) end)
    assert [] = External.children()
    assert {:ok, "PONG"} = External.command(["PING"])
  end

  test "TLS options are forwarded and Sentinel omits fixed host and port" do
    old = Application.fetch_env(:kiqside, :redis_url)

    on_exit(fn ->
      for k <- [:redis_url, :sentinel, :socket_opts], do: Application.delete_env(:kiqside, k)
      if match?({:ok, _}, old), do: Application.put_env(:kiqside, :redis_url, elem(old, 1))
    end)

    Application.put_env(:kiqside, :redis_url, "rediss://localhost")
    Application.put_env(:kiqside, :socket_opts, verify: :verify_peer)
    assert {"rediss://localhost", opts} = Redis.options(1)
    assert opts[:socket_opts][:verify] == :verify_peer

    Application.put_env(:kiqside, :sentinel,
      group: "jobs",
      sentinels: ["redis://localhost:26379"]
    )

    assert :ok = Kiqside.Config.validate!()
    assert Redis.options(1)[:sentinel][:group] == "jobs"
    refute Redis.options(1)[:host]
  end
end
