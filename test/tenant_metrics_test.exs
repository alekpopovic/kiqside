defmodule TenantMetricsTest do
  use ExUnit.Case

  test "tenant samples have distinct labels and only one counter declaration" do
    old = Application.get_env(:kiqside, :tenants, [])
    on_exit(fn -> Application.put_env(:kiqside, :tenants, old) end)
    Application.put_env(:kiqside, :tenants, ["east"])
    assert {:ok, raw} = Kiqside.Metrics.all_tenants()
    text = IO.iodata_to_binary(raw)
    assert text =~ ~s(kiqside_active{tenant="east"})
    assert text =~ ~s(kiqside_jobs_total{tenant="",outcome="ack"})
    assert length(String.split(text, "# TYPE kiqside_jobs_total")) == 2
  end
end
