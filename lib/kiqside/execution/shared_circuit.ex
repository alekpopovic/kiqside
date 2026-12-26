defmodule Kiqside.SharedCircuit do
  @moduledoc "Tenant-scoped worker isolation. A single caller probes after cooldown, using a bounded probe lease."
  alias Kiqside.Storage.Meta

  def call(worker, {threshold, ms}, fun) do
    key = "circuit:" <> Atom.to_string(worker)
    now = System.system_time(:millisecond)

    case acquire(key, now, ms) do
      {:ok, [_, _, generation]} ->
        result = fun.()
        record(key, generation, result, threshold, ms)
        result

      {:error, {:open, remaining}} ->
        {:snooze, max(1, ceil(remaining / 1000))}

      _ ->
        {:snooze, 1}
    end
  end

  defp acquire(key, now, ms) do
    case Meta.read(key, [0, 0, 0]) do
      {:ok, [_, 0, _]} = ready ->
        ready

      {:ok, _} ->
        Meta.update(key, nil, fn
          [_, until, _] when until > now -> {:error, {:open, until - now}}
          [_, 0, _] = closed -> {:ok, closed}
          [_, _, gen] -> {:ok, [0, now + ms, gen + 1]}
        end)

      error ->
        error
    end
  end

  defp record(key, generation, result, threshold, ms) do
    Meta.update(key, [0, 0, 0], fn
      [_, _, g] when g != generation -> {:error, :obsolete}
      [n, until, g] -> transition(result, n, until, g, threshold, ms)
    end)
  end

  defp transition({kind, _}, n, until, g, threshold, ms) when kind in [:error, :retry] do
    if n + 1 >= threshold or until > 0,
      do: {:ok, [0, System.system_time(:millisecond) + ms, g + 1]},
      else: {:ok, [n + 1, 0, g]}
  end

  defp transition({:snooze, _}, n, until, g, _, _), do: {:ok, [n, until, g]}
  defp transition(_, _, _, g, _, _), do: {:ok, [0, 0, g]}
end
