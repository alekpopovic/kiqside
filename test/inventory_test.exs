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

  test "redrive progresses beyond a full page of ineligible jobs" do
    Kiqside.Tenant.bind("pages-#{System.unique_integer([:positive])}")
    rows = for i <- 1..101, do: Jason.encode!(%{id: to_string(i), args: ["secret"]})
    Redis.command(["RPUSH", Config.key("dead") | rows])
    Redis.command(["LPUSH", Config.key("queue:" <> hd(Config.queues())) | rows])

    for kind <- [:ready, :dead] do
      assert {:ok, [%{"id" => "101"}]} = Inventory.list(kind, 1)
    end

    Redis.command(["LSET", Config.key("dead"), "0", "malformed"])
    assert {:ok, valid, true} = Inventory.page(:dead, 0)
    assert length(valid) == 99
    assert {:noreply, anchor, 250} = Kiqside.Redrive.handle_info(:timeout, nil)
    Redis.command(["LTRIM", Config.key("dead"), 100, -1])
    assert {:ok, [%{"id" => "101"}], nil} = Inventory.dead_page(anchor)
    assert {:noreply, nil, 30_000} = Kiqside.Redrive.handle_info(:timeout, anchor)
    assert {:ok, [], nil} = Inventory.dead_page("removed")
    assert {:error, :invalid_page} = Inventory.list(:dead, -1)
  end

  test "tail eviction relocates the cursor without replaying the first page" do
    Kiqside.Tenant.bind("eviction-#{System.system_time()}")
    rows = for n <- 1..203, do: Jason.encode!(%{id: to_string(n)})
    Redis.command(["RPUSH", Config.key("dead") | rows])
    {:ok, _, cursor} = Inventory.dead_page(nil)
    Redis.command(["LTRIM", Config.key("dead"), 0, -2])
    assert {:ok, [%{"id" => "101"} | _], next} = Inventory.dead_page(cursor)
    assert {:ok, [%{"id" => "201"}, %{"id" => "202"}], nil} = Inventory.dead_page(next)
  end
end
