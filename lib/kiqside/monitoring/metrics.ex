defmodule Kiqside.Metrics do
  @moduledoc "Prometheus text exposition for a host-managed metrics endpoint."
  defp snapshot(Kiqside.Storage.RedisBackend), do: Kiqside.Queues.metrics()

  defp snapshot(module) do
    with {:ok, stats} <- module.stats(),
         {:ok, values} <- module.counts(),
         do: {:ok, stats, values}
  end

  @doc "Collect configured tenant samples for a private host endpoint."
  def all_tenants do
    tenants = Kiqside.Config.get(:tenants, [])

    Enum.reduce_while([nil | tenants], {:ok, []}, fn id, {:ok, acc} ->
      result = if id, do: Kiqside.Tenant.run(id, &prometheus/0), else: prometheus()

      case result do
        {:ok, text} -> {:cont, {:ok, [acc, tag(text, id)]}}
        error -> {:halt, error}
      end
    end)
  end

  defp tag(text, id) do
    label = "tenant=" <> Jason.encode!(id || "")

    for line <- String.split(text, "\n", trim: true) do
      cond do
        String.starts_with?(line, "#") and is_nil(id) ->
          line <> "\n"

        String.starts_with?(line, "#") ->
          ""

        String.contains?(line, "{") ->
          String.replace(line, "{", "{" <> label <> ",", global: false) <> "\n"

        true ->
          String.replace(line, " ", "{" <> label <> "} ", global: false) <> "\n"
      end
    end
  end

  defp paused(true), do: 1
  defp paused(false), do: 0

  defp usage(stats) do
    for {metric, n} <- [
          outstanding: stats[:outstanding],
          outstanding_limit: Kiqside.Admission.limit(),
          concurrency_limit: Kiqside.Admission.concurrency()
        ],
        is_integer(n),
        do: "kiqside_#{metric} #{n}\n"
  end

  def prometheus do
    with {:ok, stats, values} <- snapshot(Kiqside.Storage.backend()) do
      gauges = for key <- [:active, :scheduled, :dead], do: "kiqside_#{key} #{stats[key]}\n"

      queues =
        for q <- stats.queues,
            do:
              "kiqside_pending{queue=#{Jason.encode!(q.name)}} #{q.size}\nkiqside_head_age_seconds{queue=#{Jason.encode!(q.name)}} #{q.head_age}\nkiqside_paused{queue=#{Jason.encode!(q.name)}} #{paused(q.paused)}\n"

      counters =
        Enum.zip_with(~w(ack dead schedule), values, fn label, v ->
          "kiqside_jobs_total{outcome=\"#{label}\"} #{v || 0}\n"
        end)

      {:ok,
       IO.iodata_to_binary([
         Kiqside.Distributions.render(),
         "kiqside_beam_bytes #{:erlang.memory(:total)}\n",
         gauges,
         usage(stats),
         queues,
         "# TYPE kiqside_jobs_total counter\n",
         counters
       ])}
    end
  end
end
