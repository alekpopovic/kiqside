defmodule Kiqside.Workflow do
  @moduledoc """
  Submit a DAG in dependency order. Each step is a {name, worker, args, options}
  tuple with an optional :after list referencing earlier step names.
  """
  alias Kiqside.Client
  alias Kiqside.Job

  def enqueue(steps) when is_list(steps) and length(steps) in 1..1000 do
    with {:ok, index, pairs} <- Enum.reduce_while(steps, {:ok, %{}, []}, &build/2),
         {:ok, _} <- Client.submit_group(Enum.reverse(pairs)) do
      {:ok, index}
    end
  end

  def enqueue(_), do: {:error, :invalid_workflow}

  defp build({name, worker, args, opts}, {:ok, index, pairs}) when is_list(opts) do
    with true <- Keyword.keyword?(opts),
         false <- Map.has_key?(index, name),
         deps = Keyword.get(opts, :after, []),
         true <- is_list(deps) and Enum.all?(deps, &Map.has_key?(index, &1)),
         ids = Enum.map(deps, &Map.fetch!(index, &1).id),
         {:ok, job} <- Job.build(worker, args, Keyword.put(opts, :depends_on, ids)),
         {:ok, json} <- Kiqside.Codec.encode(job) do
      {:cont, {:ok, Map.put(index, name, job), [{job, json} | pairs]}}
    else
      _ -> {:halt, {:error, {:invalid_step, name}}}
    end
  end

  defp build(_, _), do: {:halt, {:error, :invalid_step}}
end
