defmodule Kiqside.Retry do
  @moduledoc false
  def outcome(_, :ok), do: :ok
  def outcome(job, {:ok, value}), do: Kiqside.Result.encode(job, value)
  def outcome(job, {:discard, reason}), do: dead(failed(job, reason))

  def outcome(job, {:snooze, delay}) when is_integer(delay) and delay >= 0,
    do: schedule(job, delay)

  def outcome(job, {:retry, delay}) when is_integer(delay) and delay >= 0,
    do: retry(failed(job, :retry), delay)

  def outcome(job, {:error, reason}) do
    failure = failed(job, reason)

    case Map.get(Kiqside.Config.get(:retry_policies, %{}), failure.error_category) do
      :discard -> dead(failure)
      {limit, seconds} when job.retry_count < limit -> retry(failure, seconds)
      {_, _} -> dead(failure)
      nil -> retry(failure, delay(job, reason))
    end
  end

  def outcome(job, other), do: outcome(job, {:error, {:invalid_return, other}})

  defp retry(%{retry_count: n, max_retries: max} = job, delay) when n < max,
    do: schedule(%{job | retry_count: n + 1}, delay)

  defp retry(job, _), do: dead(job)
  defp dead(job), do: {:dead, Kiqside.Codec.encode!(job)}

  defp schedule(job, delay) do
    due = System.system_time(:millisecond) + :timer.seconds(delay)

    if job.deadline && due >= job.deadline do
      dead(failed(job, :workflow_timeout))
    else
      {:schedule, %{job | scheduled_at: due / 1000}}
    end
  end

  defp category(reason)
       when reason in [
              :timeout,
              :workflow_timeout,
              :operator_cancelled,
              :dependency_failed,
              :dependency_cancelled,
              :dependency_expired,
              :compensation_blocked,
              :missing_result
            ],
       do: Atom.to_string(reason)

  defp category({:invalid_return, _}), do: "invalid_return"
  defp category(_), do: "worker_error"

  defp failed(job, reason),
    do: %{
      job
      | error_category: category(reason),
        failed_at: System.system_time(:second),
        last_error: inspect(reason, limit: 20, printable_limit: 500)
    }

  defp delay(job, reason) do
    case Kiqside.Config.get(:retry_strategy, nil) do
      nil ->
        backoff(job.retry_count)

      module ->
        case module.delay(job, reason) do
          n when is_integer(n) and n >= 0 -> n
          _ -> backoff(job.retry_count)
        end
    end
  rescue
    _ -> backoff(job.retry_count)
  end

  defp backoff(n) when n >= 11, do: 3600

  defp backoff(n) do
    base = Integer.pow(2, n + 1)
    base + :rand.uniform(div(base, 4) + 1) - 1
  end
end
