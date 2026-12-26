defmodule Kiqside.Backoff do
  @moduledoc """
  Set retry_strategy to this module. Configure retry_delays with worker modules
  as keys and {mode, base_seconds, ceiling_seconds} as values. Modes are
  :fixed, :linear and :full_jitter. Unconfigured workers use the default delay.
  """
  def delay(job, _) do
    case Map.get(Kiqside.Config.get(:retry_delays, %{}), job.worker) do
      {mode, base, cap} when is_integer(base) and base > 0 and is_integer(cap) and cap >= base ->
        calculate(mode, job.retry_count, base, cap)

      _ ->
        :default
    end
  end

  defp calculate(:fixed, _, base, _), do: base
  defp calculate(:linear, n, base, cap), do: min((n + 1) * base, cap)

  defp calculate(:full_jitter, n, base, cap),
    do: :rand.uniform(min(base * Integer.pow(2, min(n, 32)), cap))

  defp calculate(_, _, _, _), do: :default
end
