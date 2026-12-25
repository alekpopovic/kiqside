defmodule Kiqside.Insights do
  @moduledoc "Bounded, argument-free samples for dashboards. Throughput is grouped by UTC epoch second."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def snapshot do
    prefix = Config.key("")

    with {:ok, [rows, info, audit]} <-
           Adapter.pipeline([
             ["HSCAN", prefix <> "active", 0, "COUNT", 100],
             ["INFO", "memory"],
             ["LRANGE", prefix <> "audit", 0, 49]
           ]) do
      memory = if is_binary(info), do: Regex.run(~r/used_memory:(\d+)/, info)

      active =
        case rows do
          [_, items] ->
            for raw <- Enum.take_every(tl_or_empty(items), 2),
                {:ok, %{} = j} <- [Jason.decode(raw)],
                do: Map.take(j, ~w(id queue worker depends_on))

          _ ->
            []
        end

      %{
        active: active,
        redis_bytes: if(memory, do: String.to_integer(List.last(memory))),
        audit: if(is_list(audit), do: Enum.map(audit, &Jason.decode!/1), else: [])
      }
    else
      _ -> %{active: [], redis_bytes: nil, audit: []}
    end
  end

  defp tl_or_empty([]), do: []
  defp tl_or_empty([_ | rest]), do: rest

  def summarize(rows) do
    sorted = Enum.sort(Enum.map(rows, & &1["duration_us"]))

    %{
      percentiles:
        for(
          p <- [50, 95, 99],
          into: %{},
          do: {p, Enum.at(sorted, ceil(length(sorted) * p / 100) - 1, 0)}
        ),
      throughput: rows |> Enum.frequencies_by(& &1["at"]) |> Enum.sort() |> Enum.take(-60)
    }
  end

  def audit(action, target, status, actor) do
    raw =
      Jason.encode!(%{
        at: System.system_time(:second),
        action: action,
        target: target,
        status: status,
        actor: actor
      })

    Adapter.eval(
      "redis.call('LPUSH',KEYS[1],ARGV[1]);return redis.call('LTRIM',KEYS[1],0,ARGV[2]-1)",
      ["audit"],
      [raw, Config.get(:audit_limit, 1000)]
    )
  end
end
