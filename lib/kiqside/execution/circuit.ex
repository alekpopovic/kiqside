defmodule Kiqside.Circuit do
  @moduledoc "Optional local circuit per worker and tenant. Open circuits snooze jobs without spending attempts."
  use GenServer
  alias Kiqside.Config
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(_), do: {:ok, :ets.new(__MODULE__, [:named_table, :public, write_concurrency: true])}

  def call(job, fun) do
    case Config.get(:shared_breakers, %{})[job.worker] do
      nil -> local(job, fun)
      rule -> Kiqside.SharedCircuit.call(job.worker, rule, fun)
    end
  end

  defp local(job, fun) do
    case Config.get(:worker_breakers, %{})[job.worker] do
      nil -> fun.()
      {threshold, ms} -> guarded({Kiqside.Tenant.current(), job.worker}, threshold, ms, fun)
    end
  end

  defp guarded(key, threshold, ms, fun) do
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(__MODULE__, key) do
      [{_, _, until}] when is_integer(until) and until > now ->
        {:snooze, ceil((until - now) / 1000)}

      _ ->
        result = fun.()
        record(key, result, threshold, ms)
        result
    end
  end

  defp record(key, {kind, _}, threshold, ms) when kind in [:error, :retry] do
    n = :ets.update_counter(__MODULE__, key, {2, 1}, {key, 0, nil})

    if n >= threshold,
      do: :ets.insert(__MODULE__, {key, n, System.monotonic_time(:millisecond) + ms})
  end

  defp record(_, {:snooze, _}, _, _), do: :ok
  defp record(key, _, _, _), do: :ets.delete(__MODULE__, key)
end
