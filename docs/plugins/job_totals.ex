defmodule KiqsidePlugins.JobTotals do
  @moduledoc "Per-node outcome counters since plugin startup. No job metadata is retained."
  use GenServer
  def plugin_version, do: "1.0.0"
  def compatible?(version), do: Version.match?(version, ">= 8.0.0-rc.4 and < 9.0.0-rc.0")

  @events [:stop, :reschedule, :dead]

  def start_link(_opts), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  def snapshot do
    Map.new(@events, fn event -> {event, :ets.lookup_element(__MODULE__, event, 2)} end)
  end

  @impl true
  def init(_) do
    Process.flag(:trap_exit, true)
    :ets.new(__MODULE__, [:named_table, :public, write_concurrency: true])
    for event <- @events, do: :ets.insert(__MODULE__, {event, 0})
    :telemetry.detach(__MODULE__)
    events = Enum.map(@events, &[:kiqside, :job, &1])
    :ok = :telemetry.attach_many(__MODULE__, events, &__MODULE__.count/4, nil)
    {:ok, nil}
  end

  def count([:kiqside, :job, event], _, _, _) do
    :ets.update_counter(__MODULE__, event, 1)
  rescue
    ArgumentError -> :ok
  end

  @impl true
  def terminate(_, _), do: :telemetry.detach(__MODULE__)
end
