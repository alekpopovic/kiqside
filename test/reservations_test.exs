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
end
