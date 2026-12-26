defmodule Kiqside.Executor do
  @moduledoc false
  alias Kiqside.Config

  def resolve(job, results) do
    if expired?(job), do: {:discard, :workflow_timeout}, else: resolve_status(job, results)
  end

  defp expired?(job),
    do: is_integer(job.deadline) and job.deadline <= System.system_time(:millisecond)

  def run(job) do
    if expired?(job),
      do: {:discard, :workflow_timeout},
      else: with(:ok <- Kiqside.Flow.gate(job.workflow_id, job.await), do: run_ready(job))
  end

  defp run_ready(%{depends_on: []} = job), do: resolve(job, [])

  defp run_ready(job) do
    if expired?(job), do: {:discard, :workflow_timeout}, else: dependencies(job)
  end

  defp dependencies(job) do
    case Kiqside.Storage.backend().results(job.depends_on) do
      {:ok, results} -> resolve(job, results)
      {:error, _} -> {:snooze, 5}
    end
  end

  defp resolve_status(job, results) do
    case decision(job, results) do
      :wait -> wait_for_results(job)
      :run -> perform(job)
      :skip -> :ok
      discard -> discard
    end
  end

  def decision(%{condition: "compensate"}, results) do
    cond do
      nil in results ->
        :wait

      List.last(results) in ["dead", "cancelled"] and length(results) > 2 ->
        {:discard, :compensation_blocked}

      match?(["ack", status | _] when status in ["dead", "cancelled"], results) ->
        :run

      true ->
        :skip
    end
  end

  def decision(%{condition: mode}, results) when mode in ["failure", "complete"] do
    cond do
      nil in results -> :wait
      mode == "complete" or Enum.any?(results, &(&1 in ["dead", "cancelled"])) -> :run
      true -> :skip
    end
  end

  def decision(_, results) do
    cond do
      "cancelled" in results ->
        {:discard, :dependency_cancelled}

      "dead" in results ->
        {:discard, :dependency_failed}

      Enum.all?(results, &(&1 == "ack")) ->
        :run

      true ->
        :wait
    end
  end

  defp perform(%{match_result: nil} = job), do: execute_if_current(job)

  defp perform(job) do
    case Kiqside.result(hd(job.depends_on)) do
      {:ok, v} when v == job.match_result -> execute_if_current(job)
      {:ok, _} -> :ok
      {:error, :not_found} -> {:discard, :missing_result}
      _ -> {:snooze, 1}
    end
  end

  defp execute_if_current(job) do
    if job.deadline && job.deadline <= System.system_time(:millisecond),
      do: {:discard, :workflow_timeout},
      else: invoke(job)
  end

  defp invoke(job) do
    if Kiqside.WorkerRate.allow?(job.worker), do: invoke_allowed(job), else: {:snooze, 1}
  end

  defp invoke_allowed(job) do
    result = Kiqside.Circuit.call(job, fn -> execute(job) end)
    Kiqside.Worker.notify(job, :after_perform, result)
    result
  end

  defp execute(job) do
    with {:ok, prepared} <- Kiqside.Result.inputs(job), do: Kiqside.Middleware.run(prepared)
  rescue
    error -> {:error, Exception.message(error)}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp wait_for_results(job) do
    limit =
      max(job.retain_until || 0, job.created_at * 1000) + Config.get(:result_ttl, 86_400) * 1000

    if System.system_time(:millisecond) >= limit,
      do: {:discard, :dependency_expired},
      else: {:snooze, 1}
  end
end
