defmodule Kiqside.Insights do
  @moduledoc "Bounded, argument-free samples for dashboards. Throughput is grouped by UTC epoch second."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def snapshot do
    case Kiqside.Storage.backend() do
      Kiqside.Storage.RedisBackend ->
        redis()

      b ->
        with {:ok, jobs} <- b.active(), {:ok, audit} <- Kiqside.Storage.Meta.read("audit", []) do
          active = for j <- jobs, do: Map.take(Jason.decode!(j), ~w(id queue worker depends_on))
          %{active: active, redis_bytes: nil, audit: Enum.take(audit, 50)}
        else
          _ -> %{active: [], redis_bytes: nil, audit: []}
        end
    end
  end

  defp redis do
    prefix = Config.key("")

    case Adapter.pipeline([
           ["HSCAN", prefix <> "active", 0, "COUNT", 100],
           ["INFO", "memory"],
           ["LRANGE", prefix <> "audit", 0, 49]
         ]) do
      {:ok, [rows, info, audit]} ->
        memory = if is_binary(info), do: Regex.run(~r/used_memory:(\d+)/, info)

        %{
          active: active(rows),
          redis_bytes: if(memory, do: String.to_integer(List.last(memory))),
          audit: if(is_list(audit), do: Enum.map(audit, &Jason.decode!/1), else: [])
        }

      _ ->
        %{active: [], redis_bytes: nil, audit: []}
    end
  end

  defp active(rows) do
    case rows do
      [_, items] ->
        for raw <- Enum.take_every(tl_or_empty(items), 2),
            {:ok, %{} = j} <- [Jason.decode(raw)],
            do: Map.take(j, ~w(id queue worker depends_on))

      _ ->
        []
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

    if Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend do
      record(raw)
    else
      Kiqside.Storage.Meta.update("audit", [], fn old ->
        {:ok, Enum.take([Jason.decode!(raw) | old], Config.get(:audit_limit, 1000))}
      end)
    end
  end

  defp record(raw) do
    Adapter.eval(
      "redis.call('LPUSH',KEYS[1],ARGV[1]);return redis.call('LTRIM',KEYS[1],0,ARGV[2]-1)",
      ["audit"],
      [raw, Config.get(:audit_limit, 1000)]
    )
  end
end
