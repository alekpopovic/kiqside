defmodule AdmissionTest do
  use ExUnit.Case
  alias Kiqside.Storage.Adapter

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "tenant backlog limits reject the entire batch" do
    Application.put_env(:kiqside, :tenant_limits, %{"east" => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_limits) end)

    Kiqside.Tenant.run("east", fn ->
      assert {:error, :overloaded} = Work.enqueue_bulk([[1], [2]])
      {:ok, j} = Work.enqueue_in([], 60)
      assert {:error, :overloaded} = Work.enqueue([])
      assert {:ok, 1} = Kiqside.cancel(j.id)
    end)
  end

  test "memory pressure blocks new work" do
    Application.put_env(:kiqside, :memory_limit_bytes, 1)
    on_exit(fn -> Application.delete_env(:kiqside, :memory_limit_bytes) end)
    assert {:error, :memory_pressure} = Work.enqueue([])
  end

  test "priority queues periodically yield first choice" do
    turns = for _ <- 1..6, do: hd(Kiqside.Processor.order(~w(high default low), 2))
    assert turns == ~w(high default high low high high)
  end

  test "remote notifications wake subscribers without forwarding jobs" do
    start_supervised!({Kiqside.Storage.Signals, nil})
    Registry.register(Kiqside.Wakeup, {nil, "default"}, nil)

    assert Enum.any?(1..30, fn _ ->
             Adapter.command(["PUBLISH", Kiqside.Config.key("ready"), "default"])

             receive do
               :wake -> true
             after
               40 -> false
             end
           end)
  end
end
