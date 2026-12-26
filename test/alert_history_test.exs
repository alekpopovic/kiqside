defmodule AlertHistoryTest do
  use ExUnit.Case
  alias Kiqside.{Alerts, Tenant}

  test "alerts are tenant-local and acknowledge once" do
    Tenant.bind("alarm-a")
    :ok = Alerts.publish("mail", 15)
    assert {:ok, [%{"id" => id}]} = Alerts.recent()
    Tenant.bind("alarm-b")
    assert {:ok, []} = Alerts.recent()
    Tenant.bind("alarm-a")
    assert {:ok, [%{"actor" => "admin"}]} = Alerts.acknowledge(id, "admin")
    assert {:error, :not_found} = Alerts.acknowledge(id, "again")
  end
end
