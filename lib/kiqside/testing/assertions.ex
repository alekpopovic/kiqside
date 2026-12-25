defmodule Kiqside.Testing do
  @moduledoc "Process-local job assertions. Use in an ExUnit case with mode: :manual."
  alias Kiqside.Executor

  defmacro __using__(opts) do
    quote do
      import Kiqside.Testing

      setup do
        Kiqside.Testing.mode(unquote(Keyword.get(opts, :mode, :manual)))
        :ok
      end
    end
  end

  def mode(mode) when mode in [:disabled, :manual, :inline],
    do: Process.put({__MODULE__, :mode}, mode)

  def all_enqueued, do: Process.get(__MODULE__, [])

  def local?,
    do:
      Process.get({__MODULE__, :mode}, Application.get_env(:kiqside, :testing, :live)) in [
        :manual,
        :inline
      ]

  def clear_all do
    Process.delete({Kiqside.Result, :values})
    Process.delete({__MODULE__, :results})
    Process.delete(__MODULE__)
  end

  def results, do: Process.get({__MODULE__, :results}, %{})

  defp execute(job) do
    {:ok, decoded} = Kiqside.Job.decode(Kiqside.Codec.encode!(job))
    statuses = Enum.map(job.depends_on, &Map.get(results(), &1))
    result = normalize(job, Executor.resolve(decoded, statuses))

    if match?({:ok, _}, result) do
      key = {Kiqside.Result, :values}
      Process.put(key, Map.put(Process.get(key, %{}), job.id, elem(result, 1)))
    end

    status = if success?(result), do: "ack", else: "dead"

    unless match?({:snooze, _}, result),
      do: Process.put({__MODULE__, :results}, Map.put(results(), job.id, status))

    result
  end

  defp normalize(job, {:ok, value}) do
    case Kiqside.Result.encode(job, value) do
      {:value, raw} -> Kiqside.Result.decode(raw, job.id)
      _ -> {:discard, :invalid_result}
    end
  end

  defp normalize(_, result), do: result

  def all_enqueued(opts), do: Enum.filter(all_enqueued(), &matches?(&1, opts))
  def drain_all, do: Enum.map(all_enqueued(), &perform_job(id: &1.id))

  def with_mode(mode, fun) do
    previous = mode(mode)

    try do
      fun.()
    after
      if previous,
        do: Process.put({__MODULE__, :mode}, previous),
        else: Process.delete({__MODULE__, :mode})
    end
  end

  def enqueued?(opts), do: Enum.any?(all_enqueued(), &matches?(&1, opts))
  defp matches?(job, opts), do: Enum.all?(opts, fn {k, v} -> Map.fetch!(job, k) == v end)
  defmacro assert_enqueued(opts), do: quote(do: assert(Kiqside.Testing.enqueued?(unquote(opts))))
  defmacro refute_enqueued(opts), do: quote(do: refute(Kiqside.Testing.enqueued?(unquote(opts))))
  def perform_job(worker) when is_atom(worker), do: perform_job(worker: worker)

  def perform_job(opts) do
    case Enum.find(all_enqueued(), &matches?(&1, opts)) do
      nil ->
        {:error, :not_found}

      job ->
        Process.put(__MODULE__, List.delete(all_enqueued(), job))
        result = execute(job)
        if match?({:snooze, _}, result), do: Process.put(__MODULE__, all_enqueued() ++ [job])
        result
    end
  end

  def drain_queue(queue) do
    for j <- all_enqueued(), j.queue == to_string(queue), do: perform_job(id: j.id)
  end

  def dispatch(jobs, live) do
    case Process.get({__MODULE__, :mode}, Application.get_env(:kiqside, :testing, :live)) do
      :inline ->
        inline(jobs)

      :live ->
        live.()

      :manual ->
        Process.put(__MODULE__, all_enqueued() ++ jobs)
        {:ok, 1}

      :disabled ->
        {:ok, 1}
    end
  end

  defp success?(result), do: result == :ok or match?({:ok, _}, result)

  defp inline(jobs) do
    outcomes = Enum.map(jobs, &execute/1)

    case Enum.find(outcomes, &(not success?(&1))) do
      nil -> {:ok, 1}
      result -> {:error, {:inline, result}}
    end
  end
end
