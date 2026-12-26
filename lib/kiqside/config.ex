defmodule Kiqside.Config do
  @moduledoc false
  def get(key, default), do: Application.get_env(:kiqside, key, default)
  def url, do: get(:redis_url, System.get_env("REDIS_URL", "redis://localhost:6379"))

  def key(name) do
    prefix = get(:namespace, "kiqside") <> ":" <> Kiqside.Tenant.prefix()

    base =
      if get(:adapter, nil) == Kiqside.Storage.Cluster,
        do: "{" <> Base.url_encode64(prefix, padding: false) <> "}:",
        else: prefix

    base <> name
  end

  def groups do
    case Kiqside.Runtime.get("queues") do
      nil -> static_groups()
      extra -> with_dynamic(static_groups(), extra)
    end
  end

  defp with_dynamic(static, dynamic) do
    names = Enum.flat_map(static, &elem(&1, 0))

    extra =
      for {name, count} <- dynamic,
          name not in names,
          do: {[name], count}

    static ++ Enum.sort(extra)
  end

  def static_groups do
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

  defp validate_limits! do
    for key <-
          ~w(starvation_seconds scale_wait_seconds archive_after archive_retention audit_after ets_partitions pool_size fair_every memory_limit_bytes max_pending workflow_retention outbox_retention alert_depth compress_above max_payload_bytes command_timeout connect_timeout breaker_threshold breaker_reset backoff_initial backoff_max result_ttl history_limit audit_limit dead_limit shutdown_timeout)a do
      check(key, is_integer(get(key, 1)) and get(key, 1) > 0)
    end

    check(:backoff_max, get(:backoff_max, 10_000) >= get(:backoff_initial, 250))
    check(:namespace, is_binary(get(:namespace, "kiqside")) and get(:namespace, "kiqside") != "")
    check(:batch_size, get(:batch_size, 1) in 1..100)
    check(:max_depth, get(:max_depth, 64) in 1..512)
    check(:timeout, get(:timeout, 30_000) in 1..86_400_000)
    check(:max_retries, is_integer(get(:max_retries, 3)) and get(:max_retries, 3) >= 0)
  end

  def validate! do
    validate_limits!()
    validate_storage!()

    check(
      :tenant_limits,
      is_map(get(:tenant_limits, %{})) and
        Enum.all?(get(:tenant_limits, %{}), fn {_, n} -> is_integer(n) and n > 0 end)
    )

    caps = get(:tenant_concurrency, %{})

    check(
      :tenant_concurrency,
      is_map(caps) and Enum.all?(caps, fn {_, n} -> is_integer(n) and n > 0 end)
    )

    validate_queues!()
    validate_keys!()
    check(:shared_breakers, valid_breakers?(get(:shared_breakers, %{})))
    check(:worker_breakers, valid_breakers?(get(:worker_breakers, %{})))
    check(:worker_rates, valid_breakers?(get(:worker_rates, %{})))
    validate_modules!()
    validate_extensions!()
    if url = get(:job_webhook, nil), do: check(:job_webhook, valid_alerts?(webhook: url))
    rules = get(:redrive, %{})

    check(
      :redrive,
      is_map(rules) and Enum.all?(rules, fn {w, n} -> is_atom(w) and is_integer(n) and n > 0 end)
    )

    check(:alert_endpoints, valid_alerts?(get(:alert_endpoints, [])))
    :ok
  end

  defp valid_alerts?(entries) do
    is_list(entries) and
      Enum.all?(entries, fn
        {k, url} when k in [:slack, :discord, :webhook] and is_binary(url) ->
          match?(%URI{scheme: "https", host: h} when is_binary(h), URI.parse(url))

        _ ->
          false
      end)
  end

  defp valid_breakers?(rules) do
    is_map(rules) and
      Enum.all?(rules, fn
        {w, {n, ms}} when is_atom(w) and is_integer(n) and n > 0 and is_integer(ms) and ms > 0 ->
          true

        _ ->
          false
      end)
  end

  defp validate_keys! do
    keys = get(:keyring, %{})
    active = get(:active_key, nil)

    check(
      :keyring,
      is_map(keys) and
        Enum.all?(keys, fn {id, k} -> is_binary(id) and is_binary(k) and byte_size(k) == 32 end)
    )

    check(
      :active_key,
      (is_nil(active) and (keys == %{} or not is_nil(get(:encryption_key, nil)))) or
        Map.has_key?(keys, active)
    )
  end

  defp validate_storage! do
    tenants = get(:tenants, [])

    check(
      :tenants,
      is_list(tenants) and Enum.uniq(tenants) == tenants and
        Enum.all?(tenants, &(is_binary(&1) and &1 != ""))
    )

    backend = Kiqside.Storage.backend()

    check(
      :storage,
      Code.ensure_loaded?(backend) and
        Enum.all?(Kiqside.Storage.behaviour_info(:callbacks), fn {f, n} ->
          function_exported?(backend, f, n)
        end)
    )

    adaptive = get(:adaptive, %{})
    check(:adaptive, is_map(adaptive) and Enum.all?(adaptive, &valid_bounds?/1))

    key = get(:encryption_key, nil)
    check(:encryption_key, is_nil(key) or (is_binary(key) and byte_size(key) == 32))
    check(:require_workers, not get(:require_workers, false) or get(:workers, []) != [])
  end

  defp valid_bounds?({q, {lo, hi}}) when lo in 1..100 and hi in 1..100 and lo <= hi,
    do: Enum.any?(groups(), fn {qs, _} -> qs == [q] end)

  defp valid_bounds?(_), do: false

  defp validate_weights!(names) do
    weights = get(:queue_weights, %{})

    check(
      :queue_weights,
      is_map(weights) and Enum.all?(weights, fn {q, w} -> q in names and w in 1..100 end)
    )
  end

  defp validate_queues! do
    names = queues()
    validate_weights!(names)
    bands = get(:priority_queues, %{})

    check(
      :priority_queues,
      is_map(bands) and
        Enum.all?(bands, fn {n, q} ->
          n in 0..9 and (is_binary(q) or is_atom(q)) and to_string(q) in names
        end)
    )

    Enum.each(names, &rate/1)
    for q <- names, do: count!(queue_option(q, :global_limit, 1))
    check(:queues, names != [] and names == Enum.uniq(names) and "" not in names)
    Enum.each(groups(), fn {_, n} -> count!(n) end)

    for {q, limit} <- get(:rate_limits, []) do
      check(:rate_limits, to_string(q) in names)
      rate_value(limit)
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

    if sentinel = get(:sentinel, nil) do
      check(
        :sentinel,
        Keyword.keyword?(sentinel) and is_binary(sentinel[:group]) and
          valid_urls?(sentinel[:sentinels]) and Keyword.get(sentinel, :role, :primary) == :primary
      )
    end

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

  def rate(q) do
    defaults = Map.new(get(:rate_limits, []), fn {name, v} -> {to_string(name), v} end)

    case Kiqside.Runtime.get("rate:" <> q) || queue_option(q, :rate_limit, Map.get(defaults, q)) do
      0 -> {0, 1000}
      nil -> {0, 1000}
      value -> rate_value(value)
    end
  end

  defp rate_value({n, :minute}), do: {count!(n), 60_000}
  defp rate_value({n, :second}), do: {count!(n), 1000}
  defp rate_value({n, ms}), do: {count!(n), count!(ms)}
  defp rate_value(n), do: {count!(n), 1000}

  defp validate_extensions! do
    check(:testing, get(:testing, :live) in [:live, :inline, :manual, :disabled])

    validate_notifications!()
    policies = get(:retry_policies, %{})
    check(:retry_policies, is_map(policies) and Enum.all?(policies, &valid_retry?/1))
    validate_plugins!()
  end

  defp validate_notifications! do
    if get(:redis_notifications, false),
      do:
        check(
          :redis_notifications,
          get(:adapter, Kiqside.Storage.Redis) == Kiqside.Storage.Redis and
            is_nil(get(:sentinel, nil)) and
            Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend
        )
  end

  defp valid_retry?({category, policy})
       when category in ~w(timeout invalid_return worker_error workflow_timeout operator_cancelled dependency_failed dependency_cancelled dependency_expired compensation_blocked missing_result) do
    case policy do
      :discard -> true
      {limit, seconds} -> limit in 0..1_000_000 and seconds in 0..31_536_000
      _ -> false
    end
  end

  defp valid_retry?(_), do: false

  defp validate_plugins! do
    check(:auto_migrate, is_boolean(get(:auto_migrate, false)))
    check(:storage_only, is_boolean(get(:storage_only, false)))

    Enum.each(get(:middleware, []), fn m ->
      check(:middleware, Code.ensure_loaded?(m) and function_exported?(m, :call, 2))
    end)

    if m = get(:retry_strategy, nil),
      do: check(:retry_strategy, Code.ensure_loaded?(m) and function_exported?(m, :delay, 2))

    case get(:adapter, nil) do
      Kiqside.Storage.External -> check(:connection, not is_nil(get(:connection, nil)))
      Kiqside.Storage.Cluster -> check(:cluster_urls, valid_urls?(get(:cluster_urls, [])))
      _ -> :ok
    end
  end

  defp valid_urls?(urls) do
    is_list(urls) and urls != [] and
      Enum.all?(urls, fn url ->
        uri = URI.parse(url)

        uri.scheme in ["redis", "rediss"] and is_binary(uri.host) and
          uri.path in [nil, "", "/", "/0"]
      end)
  end
end
