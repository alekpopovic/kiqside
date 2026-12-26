defmodule PolicyV6Test do
  use ExUnit.Case
  alias Kiqside.{Job, Processor}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "priority bands and explicit queue selection" do
    assert Job.new(Work, [], priority: 0).queue == "high"
    assert Job.new(Work, [], priority: 4).queue == "default"
    assert Job.new(Work, [], priority: 9).queue == "low"
    assert Job.new(Work, [], priority: 9, queue: :emails).queue == "emails"
    assert {:error, :invalid_job} = Job.build(Work, [], priority: 12)
    heads = for _ <- 1..60, do: hd(Processor.order(~w(high default low), 20))
    assert Enum.frequencies(heads) == %{"high" => 58, "default" => 1, "low" => 1}
  end

  test "independent callers share only their tenant circuit" do
    Application.put_env(:kiqside, :shared_breakers, %{Work => {2, 250}})
    on_exit(fn -> Application.delete_env(:kiqside, :shared_breakers) end)
    job = Job.new(Work, [])
    Kiqside.Tenant.bind("shared")

    for _ <- 1..2,
        do: assert({:error, :down} = Kiqside.Circuit.call(job, fn -> {:error, :down} end))

    assert {:snooze, 1} =
             Task.async(fn ->
               Kiqside.Tenant.bind("shared")
               Kiqside.Circuit.call(job, fn -> flunk() end)
             end)
             |> Task.await()

    Kiqside.Tenant.bind("other")
    assert :ok = Kiqside.Circuit.call(job, fn -> :ok end)
    Kiqside.Tenant.bind("shared")
    Process.sleep(260)
    assert :ok = Kiqside.Circuit.call(job, fn -> :ok end)
    assert :ok = Kiqside.Circuit.call(job, fn -> :ok end)
  end

  test "retry policies respect the worker cap" do
    j = %{Job.new(Work, []) | retry_count: 15}
    on_exit(fn -> Application.delete_env(:kiqside, :retry_delays) end)
    assert :default = Kiqside.Backoff.delay(j, nil)

    for {mode, range} <- [fixed: 2..2, linear: 10..10, full_jitter: 1..10] do
      Application.put_env(:kiqside, :retry_delays, %{Work => {mode, 2, 10}})
      assert Kiqside.Backoff.delay(j, nil) in range
    end
  end
end
