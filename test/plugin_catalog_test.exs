Code.require_file("../docs/plugins/job_totals.ex", __DIR__)
Code.require_file("../docs/plugins/slow_warning.ex", __DIR__)

defmodule Kiqside.PluginCatalogTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureLog
  alias KiqsidePlugins.{JobTotals, SlowWarning}

  test "catalog releases declare compatible host versions" do
    for module <- [JobTotals, SlowWarning] do
      assert module.plugin_version() == "1.0.0"
      assert module.compatible?(to_string(Application.spec(:kiqside, :vsn)))
      refute module.compatible?("7.0.0")
      refute module.compatible?("9.0.0")
    end
  end

  test "downloadable plugins observe outcomes and slow heartbeats without logging IDs" do
    start_supervised!(JobTotals)
    start_supervised!({SlowWarning, minimum: 3})
    :telemetry.execute([:kiqside, :job, :stop], %{duration: 1}, %{})
    assert %{stop: 1, dead: 0, reschedule: 0} = JobTotals.snapshot()

    log =
      capture_log(fn ->
        for n <- [2, 3],
            do: :telemetry.execute([:kiqside, :jobs, :slow], %{count: n}, %{id: "private"})
      end)

    assert log =~ "3 long-running"
    refute log =~ "2 long-running"
    refute log =~ "private"
    stop_supervised!(SlowWarning)

    assert :telemetry.list_handlers([:kiqside, :jobs, :slow])
           |> Enum.all?(&(&1.id != SlowWarning))
  end
end
