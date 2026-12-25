defmodule Kiqside.Workflow do
  @moduledoc """
  Submit a DAG in dependency order. Each step is a {name, worker, args, options}
  tuple with an optional :after list referencing earlier step names.
  """
  alias Kiqside.Client
  alias Kiqside.Job

  @type step :: {term(), module(), list(), keyword()}
  @type index :: %{optional(term()) => Job.t()}
  @type response :: {:ok, index()} | {:error, term()}
  @spec enqueue([step()]) :: response()
  def enqueue(steps) when is_list(steps) and length(steps) in 1..1000 do
    with {:ok, index, pairs} <- Enum.reduce_while(steps, {:ok, %{}, []}, &build/2),
         {:ok, _} <- Client.submit_group(Enum.reverse(pairs)) do
      {:ok, index}
    end
  end

  def enqueue(_), do: {:error, :invalid_workflow}

  @doc "Set an absolute execution deadline shared by the submitted steps."
  @spec enqueue([step()], pos_integer()) :: response()
  def enqueue(steps, ms)
      when is_list(steps) and length(steps) in 1..1000 and is_integer(ms) and ms > 0 do
    deadline = System.system_time(:millisecond) + ms

    enqueue(
      Enum.map(steps, fn
        {name, w, args, opts} = step when is_list(opts) ->
          if Keyword.keyword?(opts),
            do: {name, w, args, Keyword.put(opts, :deadline, deadline)},
            else: step

        step ->
          step
      end)
    )
  end

  def enqueue(_, _), do: {:error, :invalid_workflow}

  @doc "Best effort cancellation of pending steps. Active jobs retain ownership."
  @spec cancel(index()) :: map()
  def cancel(index), do: Map.new(index, fn {name, job} -> {name, Kiqside.cancel(job.id)} end)

  @doc "Replay dead steps in topological order after the workflow has settled."
  def resume(index) do
    jobs = Map.values(index)

    with {:ok, statuses} <- Kiqside.Storage.backend().results(Enum.map(jobs, & &1.id)) do
      if nil in statuses do
        {:error, :unfinished_or_expired}
      else
        jobs
        |> Enum.zip(statuses)
        |> Enum.filter(&dead?/1)
        |> Enum.map(&elem(&1, 0))
        |> replay([])
      end
    end
  end

  defp dead?({_, status}), do: status == "dead"
  defp replay([], done), do: {:ok, Enum.reverse(done)}

  defp replay(jobs, done) do
    ids = MapSet.new(jobs, & &1.id)
    job = Enum.find(jobs, fn j -> Enum.all?(j.depends_on, &(not MapSet.member?(ids, &1))) end)

    with {:ok, 1} <- Kiqside.retry_dead(job.id),
         do: replay(List.delete(jobs, job), [job.id | done])
  end

  @doc false
  def build({name, worker, args, opts}, {:ok, index, pairs}) when is_list(opts) do
    with true <- Keyword.keyword?(opts),
         false <- Map.has_key?(index, name),
         deps = Keyword.get(opts, :after, []),
         true <- is_list(deps) and Enum.all?(deps, &Map.has_key?(index, &1)),
         ids = Enum.map(deps, &Map.fetch!(index, &1).id),
         extra = Keyword.get(opts, :requires, []),
         true <- is_list(extra),
         ids = ids ++ extra,
         retention =
           opts[:deadline] ||
             System.system_time(:millisecond) +
               Kiqside.Config.get(:workflow_retention, 604_800) * 1000,
         opts = Keyword.put(opts, :retain_until, retention),
         {:ok, job} <- Job.build(worker, args, Keyword.put(opts, :depends_on, ids)),
         {:ok, json} <- Kiqside.Codec.encode(job) do
      {:cont, {:ok, Map.put(index, name, job), [{job, json} | pairs]}}
    else
      _ -> {:halt, {:error, {:invalid_step, name}}}
    end
  end

  def build(_, _), do: {:halt, {:error, :invalid_step}}
end
