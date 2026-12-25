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
end
