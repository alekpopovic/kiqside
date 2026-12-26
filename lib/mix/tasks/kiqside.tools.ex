defmodule Kiqside.Tools do
  @moduledoc false
  alias Kiqside.{Config, History, Insights, Nodes}

  def doctor do
    :ok = Config.validate!()

    with {:ok, stats} <- Kiqside.stats(),
         {:ok, nodes} <- Nodes.list(),
         {:ok, _} <- History.list(1) do
      {:ok,
       %{
         storage: Kiqside.Storage.backend(),
         configured: Config.groups(),
         statistics: stats,
         workers: length(nodes),
         local_beam_bytes: :erlang.memory(:total),
         local_run_queue: :erlang.statistics(:run_queue),
         warnings: warnings(stats, nodes)
       }}
    end
  end

  defp warnings(stats, nodes) do
    for {true, warning} <- [
          {nodes == [], :no_visible_heartbeats},
          {stats.dead > 0, :dead_jobs},
          {Enum.any?(stats.queues, & &1.paused), :paused_queues}
        ],
        do: warning
  end

  def inspect_job(id) do
    with {:ok, history} <- History.list(1000) do
      pending =
        case Kiqside.pending(id) do
          {:ok, j} ->
            Map.take(j, [
              :id,
              :worker,
              :queue,
              :retry_count,
              :scheduled_at,
              :deadline,
              :workflow_id
            ])

          _ ->
            nil
        end

      {:ok,
       %{
         pending: pending,
         active: Enum.find(Insights.snapshot().active, &(&1["id"] == id)),
         attempts: Enum.filter(history, &(&1["id"] == id))
       }}
    end
  end

  def top do
    with {:ok, stats} <- Kiqside.stats(),
         {:ok, nodes} <- Nodes.list(),
         {:ok, rows} <- History.list(1000) do
      {:ok, %{statistics: stats, nodes: nodes, recent: Insights.summarize(rows)}}
    end
  end

  def export(path, ids) when length(ids) in 1..100 do
    rows = Enum.map(Enum.uniq(ids), &row!/1)

    with {:ok, io} <- File.open(path, [:write, :exclusive, :binary]) do
      try do
        :ok = File.chmod(path, 0o600)
        :ok = IO.binwrite(io, rows)
        {:ok, length(rows)}
      after
        File.close(io)
      end
    end
  end

  def export(_, _), do: {:error, :expected_1_to_100_ids}

  defp row!(id) do
    case Kiqside.pending(id) do
      {:ok, %{workflow_id: nil, depends_on: [], scheduled_at: nil, deadline: nil} = j} ->
        [Jason.encode!(%{id: id, worker: inspect(j.worker), queue: j.queue, args: j.args}), "\n"]

      _ ->
        Mix.raise("Export requires independent, unscheduled pending jobs without deadlines")
    end
  end
end
