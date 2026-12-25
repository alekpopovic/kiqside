defmodule Kiqside.Job do
  @moduledoc "Serializable work item. Argument maps are decoded with string keys."
  @derive Jason.Encoder
  defstruct [
    :id,
    :worker,
    :args,
    :created_at,
    :scheduled_at,
    :started_at,
    :failed_at,
    :last_error,
    queue: "default",
    retry_count: 0,
    max_retries: 3,
    timeout: 30_000,
    tags: [],
    metadata: %{}
  ]

  @type t :: %__MODULE__{
          id: binary(),
          worker: module(),
          queue: binary(),
          args: list(),
          timeout: pos_integer(),
          retry_count: non_neg_integer(),
          max_retries: non_neg_integer()
        }
  def new(worker, args, opts \\ []) do
    %__MODULE__{
      id: Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false),
      worker: worker,
      args: args,
      created_at: System.system_time(:second),
      queue: Keyword.get(opts, :queue, "default"),
      max_retries: Keyword.get(opts, :max_retries, 3),
      timeout: Keyword.get(opts, :timeout, 30_000),
      tags: Keyword.get(opts, :tags, []),
      metadata: Keyword.get(opts, :metadata, %{})
    }
  end

  def build(worker, args, opts) do
    if is_atom(worker) and Keyword.keyword?(opts) and allowed?(worker) do
      job = new(worker, args, opts)
      validate(job)
    else
      {:error, :invalid_worker_or_options}
    end
  end

  def decode(json) do
    with {:ok, %{"worker" => name} = data} when is_binary(name) <- Jason.decode(json),
         worker = String.to_existing_atom(name),
         true <- allowed?(worker) do
      fields =
        for {key, default} <- Map.from_struct(%__MODULE__{}),
            into: %{},
            do: {key, Map.get(data, Atom.to_string(key), default)}

      validate(struct!(__MODULE__, %{fields | worker: worker}))
    else
      _ -> {:error, :invalid_job}
    end
  rescue
    ArgumentError -> {:error, :invalid_job}
  end

  defp allowed?(worker) do
    worker in Application.get_env(:kiqside, :workers, [worker]) and Code.ensure_loaded?(worker) and
      function_exported?(worker, :perform, 1) and
      Kiqside.Worker in List.flatten(
        Keyword.get_values(worker.module_info(:attributes), :behaviour)
      )
  end

  defp validate(j) do
    if is_binary(j.id) and is_list(j.args) and is_binary(j.queue) and j.queue != "" and
         is_integer(j.created_at) and is_list(j.tags) and is_map(j.metadata) and valid_limits?(j),
       do: {:ok, j},
       else: {:error, :invalid_job}
  end

  defp valid_limits?(j) do
    j.timeout in 1..86_400_000 and
      is_integer(j.retry_count) and is_integer(j.max_retries) and j.retry_count >= 0 and
      j.max_retries >= j.retry_count
  end
end
