defmodule ReservationsTest do
  use ExUnit.Case
  alias Kiqside.Config
  alias Kiqside.Storage.Redis
  alias Kiqside.Storage.Reservations

  test "acknowledgement is conditional on reservation ownership" do
    Redis.command(["LPUSH", Config.key("queue:manual"), "raw"])
    assert {:ok, token, "raw"} = Reservations.reserve(["manual"])
    assert {:ok, nil} = Reservations.reserve(["manual"])
    assert {:ok, 1} = Reservations.finish(token, :ok)
    assert {:ok, 0} = Reservations.finish(token, {:dead, "raw"})
  end

  test "expired reservations are replayed and stale ACKs cannot delete new work" do
    raw = Jason.encode!(%{queue: "lost"})
    Redis.command(["LPUSH", Config.key("queue:lost"), raw])
    {:ok, old, _} = Reservations.reserve(["lost"])
    Redis.command(["ZADD", Config.key("expires"), 0, old])
    Kiqside.Recovery.recover()
    assert {:ok, new, ^raw} = Reservations.reserve(["lost"])
    assert {:ok, 0} = Reservations.finish(old, :ok)
    assert {:ok, 1} = Reservations.finish(new, :ok)
  end
end
