defmodule ManyTest do
  use ExUnit.Case
  alias Kiqside.Storage.{Adapter, Reservations}

  test "pipeline preserves order" do
    assert {:ok, ["PONG", "yes"]} = Adapter.pipeline([["PING"], ["ECHO", "yes"]])
  end

  test "reserve up to a limit, retaining FIFO and unique leases" do
    Adapter.command(["LPUSH", Kiqside.Config.key("queue:many"), "one", "two"])
    assert {:ok, [[a, "one"], [b, "two"]]} = Reservations.reserve_many(["many"], 5)
    assert a != b
    assert {:ok, [1, 0, 1]} = Reservations.ack_many([a, a, b])
  end
end
