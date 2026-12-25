defmodule Kiqside.Metrics do
  @moduledoc "Prometheus text exposition for a host-managed metrics endpoint."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  defp counts do
    case Kiqside.Storage.backend() do
      Kiqside.Storage.RedisBackend ->
        Adapter.command(["HMGET", Config.key("counts"), "ack", "dead", "schedule"])

      module ->
        module.counts()
    end
  end

  def prometheus do
    with {:ok, stats} <- Kiqside.stats(),
         {:ok, values} <- counts() do
      gauges = for key <- [:active, :scheduled, :dead], do: "kiqside_#{key} #{stats[key]}\n"

      queues =
        for q <- stats.queues,
            do:
              "kiqside_pending{queue=#{Jason.encode!(q.name)}} #{q.size}\nkiqside_head_age_seconds{queue=#{Jason.encode!(q.name)}} #{q.head_age}\n"

      counters =
        Enum.zip_with(~w(ack dead schedule), values, fn label, v ->
          "kiqside_jobs_total{outcome=\"#{label}\"} #{v || 0}\n"
        end)

      {:ok,
       IO.iodata_to_binary([
         Kiqside.Distributions.render(),
         "kiqside_beam_bytes #{:erlang.memory(:total)}\n",
         gauges,
         queues,
         "# TYPE kiqside_jobs_total counter\n",
         counters
       ])}
    end
  end
end
