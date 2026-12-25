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
end
