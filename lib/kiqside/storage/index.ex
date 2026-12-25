defmodule Kiqside.Storage.Index do
  @moduledoc false
  def new do
    %{
      jobs: :ets.new(:jobs, [:private]),
      fifo: :ets.new(:fifo, [:private, :ordered_set]),
      timers: :ets.new(:timers, [:private, :ordered_set]),
      children: :ets.new(:children, [:private, :bag])
    }
  end

  def add(idx, rows) do
    Enum.each(rows, &insert(idx, &1))
    idx
  end

  defp insert(idx, r), do: insert(idx, r, :back)

  def insert(idx, r, pos) do
    seq = System.unique_integer([:positive, :monotonic])
    id = r["id"]

    slot =
      cond do
        r["at"] > 0 ->
          {idx.timers, {r["at"], seq}}

        r["waiting"] in [nil, []] ->
          {idx.fifo, {r["q"], {if(pos == :front, do: -seq, else: seq)}}}

        true ->
          nil
      end

    if slot, do: :ets.insert(elem(slot, 0), {elem(slot, 1), id})
    for parent <- r["waiting"] || [], do: :ets.insert(idx.children, {parent, id})
    :ets.insert(idx.jobs, {id, r, slot})
  end

  def get(idx, id) do
    case :ets.lookup(idx.jobs, id) do
      [] -> nil
      [{_, r, _}] -> r
    end
  end

  def remove(idx, r) do
    id = r["id"]
    [{_, _, slot}] = :ets.take(idx.jobs, id)
    if slot, do: :ets.delete(elem(slot, 0), elem(slot, 1))
    for parent <- r["waiting"] || [], do: :ets.delete_object(idx.children, {parent, id})
    idx
  end

  def release(idx, id) do
    for {_, child} <- :ets.lookup(idx.children, id), r = get(idx, child) do
      remove(idx, r)
      insert(idx, Map.put(r, "waiting", List.delete(r["waiting"], id)))
    end

    idx
  end

  def first(idx, q) do
    case :ets.next(idx.fifo, {q, 0}) do
      {^q, _} = key -> get(idx, :ets.lookup_element(idx.fifo, key, 2))
      _ -> nil
    end
  end

  def promote(idx, now, n \\ 0)
  def promote(_, _, 100), do: 100

  def promote(idx, now, n) do
    case :ets.first(idx.timers) do
      {t, _} = key when t <= now ->
        r = get(idx, :ets.lookup_element(idx.timers, key, 2))
        remove(idx, r)
        insert(idx, %{r | "at" => 0})
        promote(idx, now, n + 1)

      _ ->
        n
    end
  end

  def size(idx, q), do: :ets.select_count(idx.fifo, [{{{q, :_}, :_}, [], [true]}])
end
