defmodule Kiqside.Distributions do
  @moduledoc "Process-lifetime Prometheus counters and cumulative histograms per tenant and queue."
  use GenServer
  alias Kiqside.Tenant
  @bounds [0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1, 5, 30, 60]
  def start_link(_), do: GenServer.start_link(__MODULE__, [])
  @impl true
  def init(_) do
    {:ok, :ets.new(__MODULE__, [:public, :named_table, write_concurrency: true])}
  end

  def observe(event, j, m) do
    case event do
      :start ->
        sample(
          "wait",
          j.queue,
          max(
            0,
            System.system_time(:millisecond) -
              Kiqside.Queues.ready_ms(j.created_at, j.enqueued_ms, j.scheduled_at)
          )
        )

      e when e in [:stop, :dead, :reschedule] ->
        sample(
          "execution",
          j.queue,
          System.convert_time_unit(m.duration, :native, :microsecond) / 1000
        )

      _ ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  def increment(metric, label, n) do
    key = {Tenant.current(), metric, label}
    :ets.update_counter(__MODULE__, key, {2, n}, {key, 0})
  rescue
    ArgumentError -> :ok
  end

  @empty List.to_tuple(List.duplicate(0, length(@bounds) + 3))
  for {limit, index} <- Enum.with_index(@bounds) do
    defp bucket(us) when us <= unquote(round(limit * 1_000_000)), do: unquote(index)
  end

  defp bucket(_), do: length(@bounds)

  defp sample(name, queue, ms) do
    us = round(ms * 1000)
    key = {Tenant.current(), name, queue}
    bucket = bucket(us)

    :ets.update_counter(
      __MODULE__,
      key,
      [{2, us}, {3 + bucket, 1}],
      put_elem(@empty, 0, key)
    )
  end

  def render do
    tenant = Tenant.current()

    for row <- :ets.tab2list(__MODULE__),
        elem(elem(row, 0), 0) == tenant,
        do: line(Tuple.to_list(row))
  rescue
    ArgumentError -> []
  end

  defp line([{_, name, label}, n]),
    do: "kiqside_#{name}_total{worker=#{Jason.encode!(label)}} #{n}\n"

  defp line([{_, name, q}, sum | buckets]) do
    metric = "kiqside_#{name}_seconds"
    labels = "queue=" <> Jason.encode!(q)
    counts = Enum.scan(buckets, &+/2)

    values =
      Enum.zip_with(@bounds ++ ["+Inf"], counts, fn le, count ->
        "#{metric}_bucket{#{labels},le=\"#{le}\"} #{count}\n"
      end)

    [
      values,
      "#{metric}_count{#{labels}} #{List.last(counts)}\n#{metric}_sum{#{labels}} #{sum / 1_000_000}\n"
    ]
  end
end
