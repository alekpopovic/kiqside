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

  defmodule Bad do
    use Kiqside.Worker
    def perform(["throw"]), do: throw(:bad)
    def perform([]), do: {:ok, self()}
  end

  test "invalid worker output, thrown errors and isolated circuit retries" do
    alias Kiqside.{Backoff, Circuit, Executor, SharedCircuit, Testing}
    assert {:error, {:throw, :bad}} = Executor.run(Job.new(Bad, ["throw"]))

    assert {:error, {:inline, {:discard, :invalid_result}}} =
             Testing.with_mode(:inline, fn -> Bad.enqueue([]) end)

    Application.put_env(:kiqside, :worker_breakers, %{Work => {3, 1000}})
    Application.put_env(:kiqside, :retry_delays, %{Work => {:unknown, 1, 2}})

    on_exit(fn ->
      Application.delete_env(:kiqside, :worker_breakers)
      Application.delete_env(:kiqside, :retry_delays)
    end)

    Kiqside.Tenant.bind("isolated-v6")
    assert :default = Backoff.delay(Job.new(Work, []), nil)
    assert {:snooze, 1} = Circuit.call(Job.new(Work, []), fn -> {:snooze, 1} end)
    assert {:snooze, 1} = SharedCircuit.call(Work, {1, 1000}, fn -> {:snooze, 1} end)

    assert :ok =
             SharedCircuit.call(Work, {1, 1000}, fn ->
               assert {:error, :down} =
                        SharedCircuit.call(Work, {1, 1000}, fn -> {:error, :down} end)

               :ok
             end)

    assert {:snooze, 1} = SharedCircuit.call(Work, {1, 1000}, fn -> flunk() end)
  end

  test "very long executions land in the infinite histogram bucket" do
    Kiqside.Tenant.bind("tail-latency")
    j = Job.new(Work, [])

    Kiqside.Distributions.observe(:stop, j, %{
      duration: System.convert_time_unit(90, :second, :native)
    })

    assert IO.iodata_to_binary(Kiqside.Distributions.render()) =~ ~s(le="+Inf"} 1)
  end

  test "drain timeout leaves reservations suspended until resume" do
    on_exit(fn -> Kiqside.ClusterControl.resume() end)
    assert {:error, :drain_timeout} = Kiqside.ClusterControl.drain(0)
    assert Kiqside.Runtime.get("suspended")
  end
end
