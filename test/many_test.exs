defmodule ManyTest do
  alias Kiqside.Storage.RedisBackend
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

  test "unrestricted bursts reserve oldest references and leave the rest in place" do
    Kiqside.Tenant.bind("bulk")
    alias Kiqside.Config

    for i <- 1..5 do
      Adapter.command(["HSET", Config.key("jobs"), "@#{i}", to_string(i)])
      Adapter.command(["LPUSH", Config.key("queue:one"), "@#{i}"])
    end

    assert {:ok, [[a, "1"], [b, "2"], [c, "3"]]} = Reservations.reserve_many(["one"], 3)
    assert {:ok, ["@5", "@4"]} = Adapter.command(["LRANGE", Config.key("queue:one"), 0, -1])
    assert {:ok, [1, 1, 1]} = Reservations.ack_many([a, b, c])
    assert {:ok, [[_, "4"], [_, "5"]]} = Reservations.reserve_many(["one"], 5)
    assert {:ok, []} = Reservations.reserve_many(["one"], 2)
    Adapter.command(["LPUSH", Config.key("queue:one"), "@missing"])
    assert {:ok, []} = Reservations.reserve_many(["one"], 2)
  end

  defmodule Work do
    use Kiqside.Worker

    def perform([id]) do
      send(ManyTest, {:done, id, Kiqside.Worker.fence()})
      :ok
    end
  end

  test "batching matches idle processors and keeps ownership separate" do
    Process.register(self(), __MODULE__)
    Application.put_env(:kiqside, :batch_size, 8)
    Application.put_env(:kiqside, :adaptive_batch, true)
    on_exit(fn -> Application.delete_env(:kiqside, :adaptive_batch) end)
    on_exit(fn -> Application.delete_env(:kiqside, :batch_size) end)
    {:ok, jobs} = Work.enqueue_bulk(Enum.map(1..20, &[&1]))

    results =
      for _ <- 1..20 do
        assert_receive {:done, id, fence}, 2000
        {id, fence}
      end

    assert Enum.sort(Enum.map(results, &elem(&1, 0))) == Enum.to_list(1..20)
    assert length(Enum.uniq_by(results, &elem(&1, 1))) == 20

    assert Enum.any?(1..100, fn _ ->
             Process.sleep(10)

             RedisBackend.results(Enum.map(jobs, & &1.id)) ==
               {:ok, List.duplicate("ack", 20)}
           end)
  end
end
