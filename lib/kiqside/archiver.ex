defmodule Kiqside.Archiver do
  @moduledoc "Compact successfully completed workflows. Set :archive_after to seconds since the last submission to enable periodic compaction."
  use GenServer
  alias Kiqside.{Config, Flow, Storage, Tenant}
  alias Kiqside.Storage.Meta
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Tenant.bind(id)
    {:ok, nil, 60_000}
  end

  @impl true
  def handle_info(:timeout, _) do
    try do
      sweep(Config.get(:archive_after, 604_800))
    rescue
      RuntimeError -> :telemetry.execute([:kiqside, :archive, :failure], %{count: 1}, %{})
    end

    {:noreply, nil, 60_000}
  end

  def sweep(age) when is_integer(age) and age >= 0 do
    before = System.system_time(:second) - age
    Enum.count(Meta.flow_keys(), fn "flow:" <> id -> archive(id, before) == :ok end)
  end

  @doc "Search redacted archived steps by name or job and workflow IDs. Stream results without loading all definitions."
  def search(text) when is_binary(text) do
    q = String.downcase(text)
    Meta.flow_keys() |> Stream.flat_map(&matches(&1, q))
  end

  defp matches("flow:" <> id, q) do
    case Flow.get(id) do
      {:ok, %{"state" => "archived", "steps" => steps}} ->
        for step <- steps,
            String.contains?(String.downcase(Enum.join([id, step["id"], step["name"]], " ")), q),
            do: Map.put(step, "workflow_id", id)

      _ ->
        []
    end
  end

  def archive(id), do: archive(id, System.system_time(:second))

  defp archive(id, before) do
    key = "flow:" <> id
    events = "flow-events:" <> id

    with {:ok, old} when is_binary(old) <- Meta.fetch(key),
         %{"state" => "running", "submitted_at" => at} when at <= before <- Jason.decode!(old),
         {:ok, history} <- Meta.fetch(events),
         {:ok, f} <- Flow.status(id),
         true <- Enum.all?(f["steps"], &(&1["status"] == "ack")) do
      summary =
        Map.merge(f, %{"state" => "archived", "archived_at" => System.system_time(:second)})

      changes = [{key, old, Jason.encode!(summary)}, {events, history, "[]"}]

      case Storage.backend().commit([], changes) do
        {:ok, 1} -> :ok
        _ -> {:error, :conflict}
      end
    else
      {:error, _} = err -> err
      _ -> {:error, :not_ready}
    end
  end

  @doc """
  Audit a drained namespace for steps without a pending job or a retained outcome.
  Active leases and expired results can also be unresolved. Never resubmits work.
  """
  def reconcile(id) do
    with :ok <- check(id), {:ok, flow} <- Flow.status(id) do
      flow["steps"]
      |> Enum.reduce_while({:ok, []}, &inspect_step/2)
      |> case do
        {:ok, ids} -> {:ok, Enum.reverse(ids)}
        error -> error
      end
    end
  end

  defp inspect_step(%{"status" => nil, "id" => id}, {:ok, ids}) do
    case Kiqside.pending(id) do
      {:ok, _} -> {:cont, {:ok, ids}}
      {:error, :not_found} -> {:cont, {:ok, [id | ids]}}
      error -> {:halt, error}
    end
  end

  defp inspect_step(_, acc), do: {:cont, acc}

  def check(id) do
    with {:ok, f} <- Flow.get(id) do
      problems = Enum.flat_map(f["steps"], &verify(&1, f["state"]))
      if problems == [], do: :ok, else: {:error, problems}
    end
  end

  defp verify(%{"status" => "ack"}, "archived"), do: []

  defp verify(step, _) do
    with {:ok, job} <- Kiqside.Job.decode(step["raw"]),
         true <-
           job.id == step["id"] and job.depends_on == step["depends_on"] and
             job.workflow_step == step["name"] do
      []
    else
      _ -> [step["id"]]
    end
  end
end
