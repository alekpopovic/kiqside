defmodule HooksTest do
  use ExUnit.Case

  defmodule Work do
    use Kiqside.Worker
    def before_perform(_), do: {:discard, :blocked}
    def perform(_), do: :ok
    def after_perform(_, result), do: send(self(), result)
  end

  test "before can veto and after sees the outcome" do
    assert {:discard, :blocked} = Kiqside.Executor.run(Kiqside.Job.new(Work, []))
    assert_received {:discard, :blocked}
  end

  test "duplicate successful deliveries skip repeated effects" do
    job = Kiqside.Job.new(Work, [])
    assert :ok = Kiqside.Idempotency.call(job, fn _ -> :ok end)
    assert :ok = Kiqside.Idempotency.call(job, fn _ -> flunk() end)
  end

  test "circuit isolation and recovery" do
    Application.put_env(:kiqside, :worker_breakers, %{Work => {1, 200}})
    on_exit(fn -> Application.delete_env(:kiqside, :worker_breakers) end)
    job = Kiqside.Job.new(Work, [])
    assert {:error, :offline} = Kiqside.Circuit.call(job, fn -> {:error, :offline} end)
    assert {:snooze, 1} = Kiqside.Circuit.call(job, fn -> flunk() end)
    assert :ok = Kiqside.Tenant.run("west", fn -> Kiqside.Circuit.call(job, fn -> :ok end) end)
    Process.sleep(220)
    assert :ok = Kiqside.Circuit.call(job, fn -> :ok end)
  end

  test "concurrent attempt waits and receives the committed result" do
    job = Kiqside.Job.new(Work, [])

    assert {:ok, 42} =
             Kiqside.Idempotency.call(job, fn _ ->
               assert {:snooze, 1} = Kiqside.Idempotency.call(job, fn _ -> flunk() end)
               {:ok, 42}
             end)

    assert {:ok, 42} = Kiqside.Idempotency.call(job, fn _ -> flunk() end)
  end
end
