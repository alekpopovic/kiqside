defmodule Kiqside.Storage.ETS do
  @moduledoc "Volatile, single-node backend for tests and small workloads. Restarting the table owner loses all jobs."
  use GenServer
  use Kiqside.Storage.State
  alias Kiqside.Storage.State
  @impl Kiqside.Storage
  def children, do: [__MODULE__]
  def start_link(:partition), do: GenServer.start_link(__MODULE__, nil)

  def start_link(_) do
    PartitionSupervisor.start_link(
      child_spec: {__MODULE__, :partition},
      name: __MODULE__,
      partitions: Kiqside.Config.get(:ets_partitions, min(16, System.schedulers_online()))
    )
  end

  def move(id, q, pos), do: transaction({:move, id, q, pos})
  def commit(rows, changes), do: transaction({:commit, rows, changes})
  def metadata(op), do: transaction(op)
  def active, do: transaction({:active})
  def dead, do: transaction({:dead})
  def inventory(kind, offset \\ 0), do: transaction({:inventory, kind, offset})
  def history(n), do: transaction({:history, n})
  def counts, do: transaction({:counts})

  defp transaction(op),
    do:
      GenServer.call(
        {:via, PartitionSupervisor, {__MODULE__, Kiqside.Tenant.current()}},
        {Kiqside.Tenant.current(), Kiqside.Config.key(""), op}
      )

  @impl true
  def init(_), do: {:ok, %{}}
  @impl true
  def handle_call({tenant, key, op}, _, table) do
    Kiqside.Tenant.bind(tenant)

    state = Map.get_lazy(table, key, &State.empty/0)
    {reply, next} = State.run(state, op, System.system_time(:millisecond))
    {:reply, reply, Map.put(table, key, next)}
  end
end
