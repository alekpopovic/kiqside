defmodule DistributedTest do
  use ExUnit.Case
  alias Kiqside.Config
  alias Kiqside.Storage.{Adapter, Reservations}

  defp configure(opts) do
    old = Config.get(:queues, [])
    Application.put_env(:kiqside, :queues, old ++ [shared: opts])

    on_exit(fn ->
      Adapter.command(["DEL", Config.key("paused:rate:" <> Config.key("queue:shared"))])
      Application.put_env(:kiqside, :queues, old)
    end)

    Adapter.command(["LPUSH", Config.key("queue:shared"), "1", "2"])
  end

  test "global concurrency is released on completion" do
    configure(concurrency: 4, global_limit: 1)
    assert :ok = Config.validate!()
    {:ok, t, "1"} = Reservations.reserve(["shared"])
    assert {:ok, nil} = Reservations.reserve(["shared"])
    Reservations.finish(t, :ok)
    {:ok, t, "2"} = Reservations.reserve(["shared"])
    Reservations.finish(t, :ok)
  end

  test "custom rate window" do
    configure(concurrency: 2, rate_limit: {1, 200})
    {:ok, t, "1"} = Reservations.reserve(["shared"])
    Reservations.finish(t, :ok)
    assert {:ok, nil} = Reservations.reserve(["shared"])
    Process.sleep(240)
    {:ok, t, "2"} = Reservations.reserve(["shared"])
    Reservations.finish(t, :ok)
  end

  test "local resizing drains dedicated processors" do
    on_exit(fn -> Kiqside.scale(:emails, 1) end)
    assert {:ok, 3} = Kiqside.scale(:emails, 3)
    assert {:ok, %{processors: 5}} = Kiqside.health()
    assert {:ok, 0} = Kiqside.scale(:emails, 0)
    assert {:ok, %{processors: 2}} = Kiqside.health()
    assert {:error, _} = Kiqside.scale(:missing, 2)
  end

  @tag timeout: 30_000
  test "two BEAM VMs share one reservation limit and promote scheduled jobs once" do
    {:ok, peer, _} =
      :peer.start_link(%{
        connection: :standard_io,
        args: [~c"+S", ~c"2", ~c"-pa" | :code.get_path()]
      })

    try do
      :peer.call(peer, Application, :ensure_all_started, [:elixir])

      for {key, value} <- [
            namespace: Config.get(:namespace, "kiqside"),
            redis_url: Config.url(),
            queues: [other: 1]
          ] do
        :peer.call(peer, Application, :put_env, [:kiqside, key, value])
      end

      {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:kiqside])
      configure(concurrency: 1, global_limit: 1)
      :peer.call(peer, Application, :put_env, [:kiqside, :queues, Config.get(:queues, [])])
      {:ok, t, "1"} = Reservations.reserve(["shared"])
      assert {:ok, nil} = :peer.call(peer, Reservations, :reserve, [["shared"]])
      Reservations.finish(t, :ok)
      {:ok, t, "2"} = :peer.call(peer, Reservations, :reserve, [["shared"]])
      Reservations.finish(t, :ok)
      raw = Jason.encode!(%{queue: "once"})
      Adapter.command(["ZADD", Config.key("schedule"), 0, raw])
      :peer.call(peer, Kiqside.Scheduler, :promote, [])
      Kiqside.Scheduler.promote()
      assert {:ok, [^raw]} = Adapter.command(["LRANGE", Config.key("queue:once"), 0, -1])
    after
      :peer.stop(peer)
    end
  end
end
