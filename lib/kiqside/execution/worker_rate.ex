defmodule Kiqside.WorkerRate do
  @moduledoc "Fixed windows shared by worker and tenant. Configure worker_rates as a map of worker modules to {calls, milliseconds}."
  alias Kiqside.Storage.Meta

  def allow?(worker) do
    case Map.get(Kiqside.Config.get(:worker_rates, %{}), worker) do
      nil -> true
      {count, ms} -> consume(worker, count, ms)
    end
  end

  defp consume(worker, count, ms) do
    now = System.system_time(:millisecond)

    result =
      Meta.update("worker-rate:" <> Atom.to_string(worker), nil, fn
        [expires, n] when expires > now and n < count -> {:ok, [expires, n + 1]}
        [expires, _] when expires > now -> {:error, :limited}
        _ -> {:ok, [now + ms, 1]}
      end)

    match?({:ok, _}, result)
  end
end
