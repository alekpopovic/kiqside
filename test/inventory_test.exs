defmodule InventoryTest do
  use ExUnit.Case
  alias Kiqside.{Config, Inventory}
  alias Kiqside.Storage.Redis

  test "all inventory views hide payload and error text" do
    Kiqside.Tenant.bind("inventory")
    raw = Jason.encode!(%{id: "demo", args: ["secret"], last_error: "secret"})
    Redis.command(["HSET", Config.key("jobs"), "@demo", raw])
    Redis.command(["ZADD", Config.key("schedule"), "9999999999", "@demo"])
    Redis.command(["LPUSH", Config.key("queue:" <> hd(Config.queues())), "@demo"])
    Redis.command(["LPUSH", Config.key("dead"), raw])

    for kind <- [:ready, :dead, :scheduled],
        do: assert({:ok, [%{"id" => "demo"}]} == Inventory.list(kind))
  end
end
