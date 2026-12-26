defmodule RuntimeTest do
  use ExUnit.Case
  alias Kiqside.{Config, Runtime}

  test "storage-only web nodes cache tenant controls without managing processors" do
    Application.put_env(:kiqside, :storage_only, true)
    on_exit(fn -> Application.delete_env(:kiqside, :storage_only) end)
    Kiqside.Tenant.bind("east")
    assert {:noreply, nil, 2000} = Runtime.handle_info(:timeout, nil)
    refute Process.get(:applied)
  end

  test "dynamic queue names and capacity stay tenant scoped" do
    Kiqside.Tenant.bind("dynamic")
    assert {:error, :invalid_queue} = Runtime.create_queue("none", 0)
    assert {:error, :invalid_queue} = Runtime.create_queue("bad:name", 1)
    assert {:error, :invalid_capacity} = Runtime.set_capacity("new", 101)
    assert {:ok, 1} = Runtime.create_queue("reports", 2)
    assert "reports" in Config.queues()
    assert {:error, :invalid_queue} = Runtime.create_queue("reports", 3)
    assert {:ok, 1} = Runtime.set_capacity("reports", 3)
    assert Runtime.get("capacity:reports") == 3
    Kiqside.Tenant.bind(nil)
    refute "reports" in Config.queues()
  end

  test "tenant controls isolate rates and drains" do
    Kiqside.Tenant.bind("controls")
    assert {:ok, 1} = Runtime.set_rate("default", 0)
    assert {0, 1000} = Config.rate("default")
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
