defmodule Kiqside.Checkpoint do
  @moduledoc "Save a JSON cursor from a running worker. A retry of the same job can read it. Newer reservations supersede older writes."
  alias Kiqside.{Result, Worker}
  alias Kiqside.Storage.Meta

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
