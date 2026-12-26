defmodule CalendarTest do
  use ExUnit.Case
  alias Kiqside.Calendar

  test "runtime cron only allows configured workers and valid schedules" do
    Kiqside.Tenant.bind("calendar")
    Application.put_env(:kiqside, :cron_workers, [__MODULE__])
    on_exit(fn -> Application.delete_env(:kiqside, :cron_workers) end)
    assert {:error, _} = Calendar.save("daily", "bad", "CalendarTest")
    assert {:error, _} = Calendar.save("daily", "0 0 * * *", "Other")
    assert {:ok, 1} = Calendar.save("daily", "0 0 * * *", "CalendarTest")
    start_supervised!({Kiqside.Runtime, "calendar"})
    Process.sleep(100)
    assert {"runtime-daily", "0 0 * * *", "CalendarTest", true} in Kiqside.Runtime.entries()
  end
end
