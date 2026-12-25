defmodule Kiqside.Metrics do
  @moduledoc "Prometheus text exposition for a host-managed metrics endpoint."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def prometheus do
    with {:ok, stats} <- Kiqside.stats(),
         {:ok, values} <-
           Adapter.command(["HMGET", Config.key("counts"), "ack", "dead", "schedule"]) do
      gauges = for key <- [:active, :scheduled, :dead], do: "kiqside_#{key} #{stats[key]}\n"

      queues =
        for q <- stats.queues, do: "kiqside_pending{queue=#{Jason.encode!(q.name)}} #{q.size}\n"

      counters =
        Enum.zip_with(~w(ack dead schedule), values, fn label, v ->
          "kiqside_jobs_total{outcome=\"#{label}\"} #{v || 0}\n"
        end)

      {:ok,
       IO.iodata_to_binary([gauges, queues, "# TYPE kiqside_jobs_total counter\n", counters])}
    end
  end
end
