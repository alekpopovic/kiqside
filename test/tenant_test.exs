defmodule TenantTest do
  use ExUnit.Case
  alias Kiqside.Tenant

  defmodule Work do
    use Kiqside.Worker

    def perform([]) do
      send(TenantTest, {:tenant, Tenant.current()})
      :ok
    end
  end

  test "identical jobs and pause flags are isolated across tenants" do
    Process.register(self(), __MODULE__)
    on_exit(fn -> Tenant.run("east", fn -> Kiqside.resume(:emails) end) end)
    assert {:error, :unknown_tenant} = Tenant.run("unknown", fn -> flunk() end)

    {:ok, j} =
      Tenant.run("east", fn ->
        Kiqside.pause(:emails)
        Work.enqueue([], queue: :emails, unique_for: 30)
      end)

    Tenant.run("west", fn ->
      assert {:error, :not_found} = Kiqside.pending(j.id)
      assert {:ok, _} = Work.enqueue([], queue: :emails, unique_for: 30)
    end)

    assert_receive {:tenant, "west"}, 1500
    refute_received {:tenant, "east"}
    Tenant.run("east", fn -> Kiqside.resume(:emails) end)
    assert_receive {:tenant, "east"}, 1500
    assert Tenant.current() == nil
  end
end
