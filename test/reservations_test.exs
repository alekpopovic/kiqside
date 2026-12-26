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
    assert {:ok, 0} = Kiqside.Heartbeat.renew(old)
    assert {:ok, 0} = Reservations.finish(old, :ok)
    Kiqside.Recovery.recover()
    assert {:ok, new, ^raw} = Reservations.reserve(["lost"])
    assert elem(Integer.parse(new), 0) > elem(Integer.parse(old), 0)
    assert {:ok, 0} = Reservations.finish(old, :ok)
    assert {:ok, 1} = Reservations.finish(new, :ok)
  end

  test "rate limit is shared across consumers and lower priority queues can progress" do
    Application.put_env(:kiqside, :rate_limits, limited: 1)
    on_exit(fn -> Application.delete_env(:kiqside, :rate_limits) end)
    Redis.command(["LPUSH", Config.key("queue:limited"), "a", "b"])
    Redis.command(["LPUSH", Config.key("queue:other"), "c"])
    assert {:ok, t, "a"} = Reservations.reserve(["limited", "other"])
    Reservations.finish(t, :ok)
    assert {:ok, t, "c"} = Reservations.reserve(["limited", "other"])
    Reservations.finish(t, :ok)
    assert {:ok, nil} = Reservations.reserve(["limited"])
  end

  test "dead retention keeps newest entries" do
    Application.put_env(:kiqside, :dead_limit, 1)
    on_exit(fn -> Application.delete_env(:kiqside, :dead_limit) end)

    for raw <- ["first", "last"] do
      Redis.command(["LPUSH", Config.key("queue:retention"), raw])
      {:ok, t, _} = Reservations.reserve(["retention"])
      Reservations.finish(t, {:dead, raw})
    end

    assert {:ok, ["last"]} = Redis.command(["LRANGE", Config.key("dead"), 0, -1])
  end

  test "only one of 100 consumers can reserve a given payload" do
    Redis.command(["LPUSH", Config.key("queue:race"), "single"])

    claimed =
      1..100
      |> Task.async_stream(fn _ -> Reservations.reserve(["race"]) end, max_concurrency: 100)
      |> Enum.flat_map(fn
        {:ok, {:ok, nil}} -> []
        {:ok, {:ok, token, "single"}} -> [token]
      end)

    assert [token] = claimed
    Reservations.finish(token, :ok)
  end

  test "successful result TTL follows configuration" do
    Application.put_env(:kiqside, :result_ttl, 60)
    on_exit(fn -> Application.delete_env(:kiqside, :result_ttl) end)
    Redis.command(["LPUSH", Config.key("queue:ttl"), Jason.encode!(%{id: "ttl"})])
    {:ok, t, _} = Reservations.reserve(["ttl"])
    Reservations.finish(t, :ok)
    {:ok, ttl} = Redis.command(["TTL", Config.key("result:ttl")])
    assert ttl in 59..60
  end

  test "heartbeat cannot resurrect a released lease" do
    Redis.command(["LPUSH", Config.key("queue:renew"), "raw"])
    {:ok, t, _} = Reservations.reserve(["renew"])
    assert {:ok, 1} = Kiqside.Heartbeat.renew(t)
    Reservations.finish(t, :ok)
    assert {:ok, 0} = Kiqside.Heartbeat.renew(t)
  end

  test "monotonic deadline stops a delayed heartbeat before the next renewal" do
    task = Task.async(fn -> Process.sleep(:infinity) end)
    Process.unlink(task.pid)
    Kiqside.Heartbeat.start(task, "expired", 30_000, System.monotonic_time(:millisecond) - 16_000)
    assert_receive {:DOWN, _, :process, _, :killed}, 1000
  end

  test "mixed batch counts valid owners exactly once and preserves history order" do
    Kiqside.Tenant.bind("ack-order")

    for id <- 1..3 do
      Redis.command(["LPUSH", Config.key("queue:batch"), Jason.encode!(%{id: to_string(id)})])
    end

    {:ok, [[a, _], [b, _], [c, _]]} = Reservations.reserve_many(["batch"], 3)
    Redis.command(["ZADD", Config.key("expires"), 0, b])
    assert {:ok, [1, 0, 0, 0, 1]} = Reservations.ack_many([a, b, a, "missing", c])
    assert {:ok, "2"} = Redis.command(["HGET", Config.key("counts"), "ack"])
    {:ok, entries} = Redis.command(["LRANGE", Config.key("history"), 0, -1])
    assert Enum.map(entries, &Jason.decode!(&1)["id"]) == ["3", "1"]
    assert {:ok, [^b]} = Redis.command(["HKEYS", Config.key("active")])
  end
end
