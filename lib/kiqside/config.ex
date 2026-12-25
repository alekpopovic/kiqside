defmodule Kiqside.Config do
  @moduledoc false
  def get(key, default), do: Application.get_env(:kiqside, key, default)
  def url, do: get(:redis_url, System.get_env("REDIS_URL", "redis://localhost:6379"))
  def key(name), do: get(:namespace, "kiqside") <> ":" <> name

  def groups do
    case get(:queues, nil) do
      nil ->
        [{~w(high default low), String.to_integer(System.get_env("KIQSIDE_CONCURRENCY", "5"))}]

      queues ->
        Enum.map(queues, fn {name, n} -> {[to_string(name)], n} end)
    end
  end

  def queues, do: Enum.flat_map(groups(), &elem(&1, 0))
  def count!(n) when is_integer(n) and n > 0, do: n
  def count!(_), do: raise(ArgumentError, "expected positive concurrency")
end
