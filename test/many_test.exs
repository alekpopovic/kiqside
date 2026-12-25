defmodule ManyTest do
  use ExUnit.Case
  alias Kiqside.Storage.{Adapter, Reservations}

  test "reserve up to a limit, retaining FIFO and unique leases" do
    Adapter.command(["LPUSH", Kiqside.Config.key("queue:many"), "one", "two"])
    assert {:ok, [[a, "one"], [b, "two"]]} = Reservations.reserve_many(["many"], 5)
    assert a != b
    for t <- [a, b], do: assert({:ok, 1} = Reservations.finish(t, :ok))
  end
end
