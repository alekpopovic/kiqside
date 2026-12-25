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
        Enum.map(queues, fn {name, n} ->
          {[to_string(name)], if(is_list(n), do: Keyword.fetch!(n, :concurrency), else: n)}
        end)
    end
  end

  def queues, do: Enum.flat_map(groups(), &elem(&1, 0))
  def count!(n) when is_integer(n) and n > 0, do: n
  def count!(_), do: raise(ArgumentError, "expected positive concurrency")

  def validate! do
    for key <-
          ~w(pool_size command_timeout connect_timeout breaker_threshold breaker_reset backoff_initial backoff_max result_ttl history_limit dead_limit shutdown_timeout)a do
      check(key, is_integer(get(key, 1)) and get(key, 1) > 0)
    end

    check(:backoff_max, get(:backoff_max, 10000) >= get(:backoff_initial, 250))
    check(:namespace, is_binary(get(:namespace, "kiqside")) and get(:namespace, "kiqside") != "")
    check(:timeout, get(:timeout, 30_000) in 1..86_400_000)
    check(:max_retries, is_integer(get(:max_retries, 3)) and get(:max_retries, 3) >= 0)
    validate_queues!()
    validate_modules!()
    :ok
  end

  defp validate_queues! do
    names = queues()
    for q <- names, do: count!(queue_option(q, :global_limit, 1))
    check(:queues, names != [] and names == Enum.uniq(names) and "" not in names)
    Enum.each(groups(), fn {_, n} -> count!(n) end)

    for {q, limit} <- get(:rate_limits, []) do
      check(:rate_limits, to_string(q) in names)
      count!(limit)
    end
  end

  defp validate_modules! do
    check(
      :redis_url,
      URI.parse(url()).scheme in ~w(redis rediss) and is_binary(URI.parse(url()).host)
    )

    Enum.each(get(:workers, []), fn w ->
      check(:workers, Code.ensure_loaded?(w) and function_exported?(w, :perform, 1))
    end)

    Enum.each(get(:cron, []), &Kiqside.Cron.parse/1)
    adapter = get(:adapter, Kiqside.Storage.Redis)

    check(
      :adapter,
      Code.ensure_loaded?(adapter) and function_exported?(adapter, :children, 0) and
        function_exported?(adapter, :command, 1)
    )
  end

  defp check(_, true), do: :ok
  defp check(key, false), do: raise(ArgumentError, "invalid Kiqside configuration for #{key}")

  def queue_option(queue, key, default) do
    Enum.find_value(get(:queues, []) || [], default, fn {q, opts} ->
      if to_string(q) == queue and is_list(opts), do: Keyword.get(opts, key)
    end)
  end
end
