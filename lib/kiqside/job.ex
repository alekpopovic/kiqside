defmodule Kiqside.Job do
  @moduledoc "Serializable work item. Argument maps are decoded with string keys."
  alias Kiqside.Config
  @compile {:no_warn_undefined, Kiqside.Tracing}
  @derive Jason.Encoder
  defstruct [
    :id,
    :worker,
    :args,
    :created_at,
    :enqueued_ms,
    :scheduled_at,
    :started_at,
    :failed_at,
    :deadline,
    :workflow_id,
    :workflow_step,
    :await,
    :trace_context,
    :match_result,
    :retain_until,
    :last_error,
    :error_category,
    version: 1,
    pass_results: false,
    condition: "success",
    depends_on: [],
    unique_for: 0,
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
  @spec new(module(), list(), keyword()) :: t()
  def new(worker, args, opts \\ []) do
    %__MODULE__{
      id: Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false),
      worker: worker,
      args: args,
      created_at: System.system_time(:second),
      enqueued_ms: System.system_time(:millisecond),
      deadline: Keyword.get(opts, :deadline),
      workflow_id: opts[:workflow_id],
      workflow_step: opts[:workflow_step],
      await: opts[:await],
      trace_context: capture_trace(),
      match_result: opts[:match_result],
      retain_until: Keyword.get(opts, :retain_until),
      pass_results: Keyword.get(opts, :pass_results, false),
      condition: Keyword.get(opts, :condition, "success"),
      depends_on: Keyword.get(opts, :depends_on, []),
      unique_for: Keyword.get(opts, :unique_for, 0),
      queue: route(opts),
      max_retries: Keyword.get(opts, :max_retries, Config.get(:max_retries, 3)),
      timeout: Keyword.get(opts, :timeout, Config.get(:timeout, 30_000)),
      tags: Keyword.get(opts, :tags, []),
      metadata: Keyword.get(opts, :metadata, %{})
    }
  end

  @spec build(module(), list(), keyword()) :: {:ok, t()} | {:error, term()}
  def build(worker, args, opts) do
    with {:ok, job} <- construct(worker, args, opts), do: Kiqside.Payload.validate(job)
  end

  @doc false
  def prepare(worker, args, opts, at) do
    with {:ok, base} <- construct(worker, args, opts),
         job = %{base | scheduled_at: at},
         {:ok, plain} <- Kiqside.Payload.checked_json(job),
         {:ok, encoded} <- Kiqside.Codec.prepared(job, plain),
         do: {:ok, job, encoded}
  end

  defp construct(worker, args, opts) do
    if is_atom(worker) and Keyword.keyword?(opts) and allowed?(worker) do
      defaults =
        if function_exported?(worker, :__kiqside_options__, 0),
          do: worker.__kiqside_options__(),
          else: []

      job = new(worker, args, Keyword.merge(defaults, opts))
      validate(job)
    else
      {:error, :invalid_worker_or_options}
    end
  end

  @spec decode(binary()) :: {:ok, t()} | {:error, term()}
  def decode(json) do
    with {:ok, %{"worker" => name} = data} when is_binary(name) <- Jason.decode(json),
         true <- Map.get(data, "version", 0) in [0, 1],
         data = Kiqside.Codec.unpack(data),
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
    _ -> {:error, :invalid_job}
  end

  defp capture_trace do
    if Kiqside.Tracing in Config.get(:middleware, []), do: Kiqside.Tracing.inject()
  end

  defp route(opts) do
    case {Keyword.fetch(opts, :queue), opts[:priority]} do
      {{:ok, q}, _} ->
        queue_name(q)

      {:error, n} when is_integer(n) and n in 0..9 ->
        Map.get(Config.get(:priority_queues, %{}), n, default_band(n)) |> queue_name()

      {:error, nil} ->
        "default"

      {:error, other} ->
        queue_name(other)
    end
  end

  @doc "Resolve a global priority rank through configured queue bands."
  def priority_queue(rank) when rank in 0..9, do: route(priority: rank)

  defp default_band(n) when n < 3, do: "high"
  defp default_band(n) when n < 7, do: "default"
  defp default_band(_), do: "low"
  defp queue_name(q) when is_atom(q), do: Atom.to_string(q)
  defp queue_name(q), do: q

  defp allowed?(worker) do
    worker in Application.get_env(:kiqside, :workers, [worker]) and Code.ensure_loaded?(worker) and
      function_exported?(worker, :perform, 1) and
      Kiqside.Worker in List.flatten(
        Keyword.get_values(worker.module_info(:attributes), :behaviour)
      )
  end

  defp validate(j) do
    if is_binary(j.id) and is_list(j.args) and j.queue in Config.queues() and
         valid_metadata?(j) and valid_limits?(j) and
         valid_dependencies?(j) and valid_signal?(j),
       do: with(:ok <- Kiqside.Schema.validate(j.worker, j.args), do: {:ok, j}),
       else: {:error, :invalid_job}
  end

  defp valid_metadata?(j),
    do:
      is_integer(j.created_at) and timestamp?(j.enqueued_ms) and is_list(j.tags) and
        is_map(j.metadata)

  defp valid_signal?(%{await: nil}), do: true

  defp valid_signal?(j),
    do: is_binary(j.workflow_id) and is_binary(j.await) and byte_size(j.await) in 1..128

  defp valid_dependencies?(j),
    do:
      (is_nil(j.match_result) or j.depends_on != []) and is_boolean(j.pass_results) and
        valid_ids?(j.depends_on) and
        j.condition in ~w(success failure complete compensate)

  defp valid_ids?(ids), do: is_list(ids) and length(ids) <= 1000 and Enum.all?(ids, &is_binary/1)

  defp timestamp?(value), do: is_nil(value) or is_integer(value)

  defp valid_limits?(j) do
    timestamp?(j.retain_until) and
      timestamp?(j.deadline) and j.unique_for in 0..31_536_000 and
      j.timeout in 1..86_400_000 and
      is_integer(j.retry_count) and is_integer(j.max_retries) and j.retry_count >= 0 and
      j.max_retries >= j.retry_count
  end
end
