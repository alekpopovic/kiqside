defmodule Kiqside.Storage.Breaker do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(nil),
    do: {:ok, :ets.new(__MODULE__, [:named_table, :public, :set, write_concurrency: true])}

  def call(id, fun) do
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(__MODULE__, id) do
      [{_, _, until}] when is_integer(until) and until > now -> {:error, :circuit_open}
      _ -> record(id, fun.())
    end
  end

  defp record(id, {:error, reason} = result) when not is_struct(reason, Redix.Error) do
    failures = :ets.update_counter(__MODULE__, id, {2, 1}, {id, 0, nil})

    if failures >= Config.get(:breaker_threshold, 5) do
      :ets.insert(
        __MODULE__,
        {id, failures, System.monotonic_time(:millisecond) + Config.get(:breaker_reset, 2000)}
      )
    end

    result
  end

  defp record(id, result) do
    :ets.delete(__MODULE__, id)
    result
  end
end
