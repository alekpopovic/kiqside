defmodule RuntimeTest do
  use ExUnit.Case
  alias Kiqside.{Config, Runtime}

  test "tenant controls isolate rates and drains" do
    Kiqside.Tenant.bind("controls")
    assert {:ok, 1} = Runtime.set_rate("default", 12)
    assert {12, 1000} = Config.rate("default")
    assert {:error, :unknown_queue} = Runtime.set_rate("missing", 1)
    assert {:ok, 1} = Runtime.suspend(true)
    assert Runtime.get("suspended")
    Kiqside.Tenant.bind(nil)
    refute Runtime.get("suspended")
  end

  test "quarantine excludes bytes from monitoring" do
    Kiqside.Tenant.bind("isolated")
    assert {:ok, _} = Kiqside.Quarantine.report("private")
    assert {:ok, [%{"bytes" => 7}] = rows} = Kiqside.Quarantine.list()
    refute inspect(rows) =~ "private"
  end

  test "drain coordinates configured tenants and restores caller context" do
    on_exit(fn -> Kiqside.ClusterControl.resume() end)
    Kiqside.Tenant.bind("east")
    assert :ok = Kiqside.ClusterControl.drain(5000)
    assert Runtime.get("suspended")
    assert :ok = Kiqside.ClusterControl.resume()
    refute Runtime.get("suspended")
    assert Kiqside.Tenant.current() == "east"
  end
end
