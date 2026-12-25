defmodule Kiqside.Storage.ETS do
  @moduledoc "Volatile, single-node backend for tests and small workloads. Restarting the table owner loses all jobs."
  use GenServer
  use Kiqside.Storage.State
  alias Kiqside.Storage.State
  @impl Kiqside.Storage
  def children, do: [__MODULE__]
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  defp transaction(op),
    do: GenServer.call(__MODULE__, {Kiqside.Tenant.current(), Kiqside.Config.key(""), op})

  @impl true
  def init(_), do: {:ok, :ets.new(__MODULE__, [:private])}
  @impl true
  def handle_call({tenant, key, op}, _, table) do
    Kiqside.Tenant.bind(tenant)

    state =
      case :ets.lookup(table, key) do
        [] -> State.empty()
        [{_, s}] -> s
      end

    {reply, next} = State.run(state, op, System.system_time(:millisecond))
    if state != next, do: :ets.insert(table, {key, next})
    {:reply, reply, table}
  end
end
