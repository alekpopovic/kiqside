defmodule Kiqside.Checkpoint do
  @moduledoc "Save a JSON cursor from a running worker. A retry of the same job can read it. Newer reservations supersede older writes."
  alias Kiqside.{Result, Worker}
  alias Kiqside.Storage.Meta

  @doc "Request a cooperative pause at the next yield point. Resume with resume/1."
  def pause(id) when is_binary(id), do: set_pause(id, true)
  def resume(id) when is_binary(id), do: set_pause(id, false)

  defp set_pause(id, paused) do
    Meta.update("paused_jobs", %{}, fn jobs ->
      next = if paused, do: Map.put(jobs, id, true), else: Map.delete(jobs, id)
      if map_size(next) <= 1000, do: {:ok, next}, else: {:error, :limit}
    end)
  end

  @doc "Save progress. Propagate a snooze to relinquish the lease when a pause is requested."
  def yield_at(cursor) do
    with {:ok, job, _} <- context(),
         :ok <- save(cursor),
         {:ok, paused} <- Meta.read("paused_jobs", %{}) do
      if paused[job.id], do: {:snooze, 5}, else: :ok
    end
  end

  def save(value) do
    with {:ok, job, fence} <- context(),
         {:value, raw} <- Result.encode(job, value),
         {:ok, _} <-
           Meta.update("cursor:" <> job.id, nil, fn
             [previous, _] when previous > fence -> {:error, :stale}
             _ -> {:ok, [fence, raw]}
           end) do
      :ok
    else
      {:dead, _} -> {:error, :invalid_checkpoint}
      other -> other
    end
  end

  def read do
    with {:ok, job, _} <- context(),
         {:ok, [_, raw]} <- Meta.read("cursor:" <> job.id, nil) do
      Result.decode(raw, job.id)
    else
      {:ok, nil} -> {:error, :not_found}
      error -> error
    end
  end

  defp context do
    case {Process.get(:kiqside_running), Worker.fence()} do
      {job, fence} when is_map(job) and is_integer(fence) -> {:ok, job, fence}
      _ -> {:error, :outside_worker}
    end
  end
end
