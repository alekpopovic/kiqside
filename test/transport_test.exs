defmodule TransportTest do
  use ExUnit.Case
  alias Kiqside.Storage.{Adapter, Redis}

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
    for _ <- 1..5, do: Kiqside.Storage.Breaker.call(key, fn -> {:error, :timeout} end)
    assert {:error, :circuit_open} = Kiqside.Storage.Breaker.call(key, fn -> flunk() end)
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
    assert [] = Kiqside.Storage.External.children()
    assert {:ok, "PONG"} = Kiqside.Storage.External.command(["PING"])
  end
end
