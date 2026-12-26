defmodule Kiqside.Storage.State do
  @moduledoc false
  alias Kiqside.{Codec, Config, Job}

  alias Kiqside.Storage.Index

  defmacro __using__(_) do
    quote unquote: false do
      @behaviour Kiqside.Storage
      for {name, arity} <- Kiqside.Storage.behaviour_info(:callbacks), name != :children do
        params = Macro.generate_arguments(arity, __MODULE__)

        @impl Kiqside.Storage
        def unquote(name)(unquote_splicing(params)),
          do: transaction({unquote(name), unquote_splicing(params)})
      end
    end
  end

  def empty,
    do: %{
      "meta" => %{},
      "history" => [],
      "counts" => %{},
      "ready" => Index.new(),
      "active" => %{},
      "dead" => [],
      "paused" => [],
      "unique" => %{},
      "results" => %{},
      "fence" => 0,
      "rates" => %{}
    }

  def run(state, op, now) when elem(op, 0) not in [:recover],
    do: step(state, op, now)

  def run(state, op, now) do
    s =
      state
      |> Map.update!("unique", &Map.reject(&1, fn {_, expires} -> expires <= now end))
      |> Map.update!("results", &Map.reject(&1, fn {_, [_, _, expires]} -> expires <= now end))

    step(s, op, now)
  end

  defp insert_rows(s, [], _), do: {{:ok, 1}, s}
  defp insert_rows(s, rows, now), do: step(s, {:enqueue, rows}, now)

  defp put_meta({k, _, v}, m), do: Map.put(m, k, v)

  defp step(s, {:commit, rows, changes}, now) do
    if Enum.all?(changes, fn {k, old, _} -> s["meta"][k] == old end) do
      case insert_rows(s, rows, now) do
        {{:ok, 1}, next} ->
          meta = Enum.reduce(changes, next["meta"], &put_meta/2)
          {{:ok, 1}, %{next | "meta" => meta}}

        other ->
          other
      end
    else
      {{:error, :conflict}, s}
    end
  end

  defp step(s, {:enqueue, rows}, now) do
    limit = Kiqside.Admission.limit()

    if limit > 0 and
         :ets.info(s["ready"].jobs, :size) + map_size(s["active"]) + length(rows) > limit,
       do: {{:ok, -1}, s},
       else: enqueue(s, rows, now)
  end

  defp step(s, {:reserve, queues}, now) do
    controls = Jason.decode!(s["meta"]["controls"] || "{}")
    limit = Kiqside.Admission.concurrency()

    queues =
      if controls["suspended"] || (limit > 0 and map_size(s["active"]) >= limit),
        do: [],
        else: queues

    case Enum.find_value(queues, &candidate(s, &1, now)) do
      nil ->
        {{:ok, nil}, s}

      r ->
        fence = s["fence"] + 1
        token = "#{fence}:" <> Base.url_encode64(:crypto.strong_rand_bytes(16))
        active = Map.put(s["active"], token, [r, now + 15_000])
        rates = rate(s, r["q"], now)

        {{:ok, token, r["raw"]},
         %{
           s
           | "fence" => fence,
             "ready" => Index.remove(s["ready"], r),
             "active" => active,
             "rates" => rates
         }}
    end
  end

  defp step(s, {:move, id, q, pos}, _) do
    idx = s["ready"]

    case Index.get(idx, id) do
      %{"at" => 0, "raw" => raw} = r ->
        with true <- r["waiting"] in [nil, []],
             {:ok, new} <- Kiqside.Move.encode(raw, q) do
          Index.remove(idx, r)
          Index.insert(idx, %{r | "q" => q, "raw" => new}, pos)
          {{:ok, 1}, s}
        else
          false -> {{:ok, 0}, s}
          error -> {error, s}
        end

      _ ->
        {{:ok, 0}, s}
    end
  end

  defp step(s, {:flows, _}, _) do
    keys = for {"flow:" <> _ = key, _} <- s["meta"], do: key
    {{:ok, keys, :done}, s}
  end

  defp step(s, {:delete, k}, _), do: {{:ok, 1}, update_in(s["meta"], &Map.delete(&1, k))}

  defp step(s, {:get, k}, _), do: {{:ok, s["meta"][k]}, s}

  defp step(s, {:put, k, old, v}, _) do
    if s["meta"][k] == old, do: {{:ok, 1}, put_in(s, ["meta", k], v)}, else: {{:ok, 0}, s}
  end

  defp step(s, {:inventory, :dead, offset}, _),
    do: {{:ok, Enum.map(Enum.slice(s["dead"], offset, 100), & &1["raw"])}, s}

  defp step(s, {:inventory, kind, offset}, _) do
    idx = s["ready"]
    table = if kind == :scheduled, do: idx.timers, else: idx.fifo

    jobs =
      Stream.iterate(:ets.first(table), &:ets.next(table, &1))
      |> Stream.take_while(&(&1 != :"$end_of_table"))
      |> Stream.drop(offset)
      |> Enum.take(100)
      |> Enum.map(fn k -> Index.get(idx, :ets.lookup_element(table, k, 2))["raw"] end)

    {{:ok, jobs}, s}
  end

  defp step(s, {:dead_page, anchor}, _) do
    rows =
      s["dead"] |> Enum.drop_while(&(anchor != nil and &1["raw"] != anchor)) |> Enum.take(101)

    {{:ok, Enum.map(rows, & &1["raw"])}, s}
  end

  defp step(s, {:dead}, _), do: {{:ok, Enum.map(Enum.take(s["dead"], 100), & &1["raw"])}, s}

  defp step(s, {:active}, _),
    do: {{:ok, Enum.map(Enum.take(s["active"], 100), fn {_, [r, _]} -> r["raw"] end)}, s}

  defp step(s, {:history, n}, _), do: {{:ok, Enum.take(s["history"], n)}, s}
  defp step(s, {:counts}, _), do: {{:ok, Enum.map(~w(ack dead schedule), &s["counts"][&1])}, s}

  defp step(s, {:finish, token, outcome, us}, now) do
    case s["active"][token] do
      [r, t] when t > now ->
        e = Kiqside.History.event(r["raw"], outcome, us)

        s = %{
          s
          | "history" => Enum.take([e | s["history"]], Config.get(:history_limit, 1000)),
            "counts" => Map.update(s["counts"], e["status"], 1, &(&1 + 1))
        }

        {{:ok, 1}, finish(update_in(s["active"], &Map.delete(&1, token)), r, outcome, now)}

      _ ->
        {{:ok, 0}, s}
    end
  end

  defp step(s, {:renew, token}, now) do
    case s["active"][token] do
      [r, t] when t > now -> {{:ok, 1}, put_in(s, ["active", token], [r, now + 15_000])}
      _ -> {{:ok, 0}, s}
    end
  end

  defp step(s, {:recover}, now) do
    {expired, live} = Enum.split_with(s["active"], fn {_, [_, t]} -> t <= now end)
    replay = for {_, [r, _]} <- expired, do: r

    {{:ok, length(replay)},
     %{s | "active" => Map.new(live), "ready" => Index.add(s["ready"], replay)}}
  end

  defp step(s, {:promote}, now) do
    {{:ok, Index.promote(s["ready"], now)}, s}
  end

  defp step(s, {cmd, id}, now) when cmd in [:pending, :cancel, :retry_dead] do
    rows = if cmd == :retry_dead, do: s["dead"], else: s["ready"]

    r = if cmd == :retry_dead, do: Enum.find(rows, &(&1["id"] == id)), else: Index.get(rows, id)

    case r do
      nil ->
        {{:error, :not_found}, s}

      r when cmd == :pending ->
        {Job.decode(r["raw"]), s}

      r when cmd == :cancel ->
        {{:ok, 1}, record(%{s | "ready" => Index.remove(rows, r)}, r, "cancelled", nil, now)}

      r ->
        replay(s, r)
    end
  end

  defp step(s, {cmd, q}, _) when cmd in [:pause, :resume] do
    name = to_string(q)

    if name in Config.queues() do
      paused =
        if cmd == :pause,
          do: Enum.uniq([name | s["paused"]]),
          else: List.delete(s["paused"], name)

      {{:ok, abs(length(paused) - length(s["paused"]))}, %{s | "paused" => paused}}
    else
      {{:error, :unknown_queue}, s}
    end
  end

  defp step(s, {:stats}, _) do
    queues =
      for q <- Config.queues(),
          do: %{
            name: q,
            paused: q in s["paused"],
            head_age: Kiqside.Queues.age(Index.first(s["ready"], q)["raw"]),
            size: Index.size(s["ready"], q)
          }

    {{:ok,
      %{
        queues: queues,
        outstanding: :ets.info(s["ready"].jobs, :size) + map_size(s["active"]),
        active: map_size(s["active"]),
        dead: length(s["dead"]),
        scheduled: :ets.info(s["ready"].timers, :size)
      }}, s}
  end

  defp step(s, {:results, ids}, now),
    do: {{:ok, Enum.map(ids, &result(s, &1, 0, now))}, s}

  defp step(s, {:value, id}, now), do: {{:ok, result(s, id, 1, now)}, s}

  defp result(s, id, i, now) do
    case s["results"][id] do
      [_, _, expires] = record when expires > now -> Enum.at(record, i)
      _ -> nil
    end
  end

  defp group_row({j, raw, _, _}, ids) do
    waits = j.depends_on |> Enum.uniq() |> Enum.filter(&MapSet.member?(ids, &1))
    Map.put(row(j, raw), "waiting", waits)
  end

  defp row(j, raw),
    do: %{
      "raw" => raw,
      "q" => j.queue,
      "id" => j.id,
      "at" => ceil((j.scheduled_at || 0) * 1000),
      "deps" => j.depends_on
    }

  defp candidate(s, q, now) do
    {limit, _} = Config.rate(q)
    max = Config.queue_option(q, :global_limit, 0)
    [n, t] = s["rates"][q] || [0, 0]
    active = Enum.count(s["active"], fn {_, [r, _]} -> r["q"] == q end)

    unless q in s["paused"] or (limit > 0 and t > now and n >= limit) or
             (max > 0 and active >= max) do
      Index.first(s["ready"], q)
    end
  end

  defp rate(s, q, now) do
    {_, ms} = Config.rate(q)
    [n, t] = s["rates"][q] || [0, 0]
    Map.put(s["rates"], q, if(t > now, do: [n + 1, t], else: [1, now + ms]))
  end

  defp finish(s, r, :ok, now), do: record(s, r, "ack", nil, now)
  defp finish(s, r, {:value, v}, now), do: record(s, r, "ack", v, now)

  defp finish(s, _, {:schedule, j}, _),
    do: %{s | "ready" => Index.add(s["ready"], [row(j, Codec.encode!(j))])}

  defp finish(s, r, {:dead, raw}, now) do
    {dead, evicted} =
      Enum.split([%{r | "raw" => raw} | s["dead"]], Config.get(:dead_limit, 10_000))

    s = Enum.reduce(evicted, s, &forget(&2, &1["id"]))
    record(%{s | "dead" => dead}, r, "dead", nil, now)
  end

  defp forget(s, id),
    do: update_in(s["meta"], &Map.drop(&1, ["cursor:" <> id, "pause:" <> id, "redrive:" <> id]))

  defp record(s, r, status, value, now) do
    id = r["id"]
    retain = Jason.decode!(r["raw"])["retain_until"] || now

    ready = Index.release(s["ready"], id)
    s = if status == "ack", do: forget(s, id), else: s

    put_in(%{s | "ready" => ready}, ["results", id], [
      status,
      value,
      max(now, retain) + Config.get(:result_ttl, 86_400) * 1000
    ])
  end

  defp replay(s, r) do
    limit = Kiqside.Admission.limit()

    if limit > 0 and :ets.info(s["ready"].jobs, :size) + map_size(s["active"]) >= limit,
      do: {{:error, :overloaded}, s},
      else: restore_dead(s, r)
  end

  defp restore_dead(s, r) do
    case Job.decode(r["raw"]) do
      {:ok, j} ->
        job = Kiqside.Queues.replay(j)

        {{:ok, 1},
         %{
           s
           | "ready" => Index.add(s["ready"], [row(job, Codec.encode!(job))]),
             "dead" => List.delete(s["dead"], r),
             "results" => Map.delete(s["results"], j.id)
         }}

      error ->
        {error, s}
    end
  end

  defp enqueue(s, rows, now) do
    keys = for {_, _, k, ttl} <- rows, ttl > 0, do: k

    if Enum.uniq(keys) != keys or Enum.any?(keys, &((s["unique"][&1] || 0) > now)) do
      {{:ok, 0}, s}
    else
      unique = for {_, _, k, ttl} <- rows, ttl > 0, into: s["unique"], do: {k, now + ttl * 1000}
      ids = MapSet.new(rows, &elem(&1, 0).id)
      ready = Enum.map(rows, &group_row(&1, ids))
      {{:ok, 1}, %{s | "unique" => unique, "ready" => Index.add(s["ready"], ready)}}
    end
  end
end
