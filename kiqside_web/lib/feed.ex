defmodule Kiqside.Web.Feed do
  @moduledoc "Optional shared dashboard reads. Start after the host PubSub."
  use GenServer
  def start_link(bus), do: GenServer.start_link(__MODULE__, bus, name: __MODULE__)

  def init(bus) do
    :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])
    :ets.new(:ks_drafts, [:named_table, :private])
    schedule()
    {:ok, {bus, %{}}}
  end

  defp schedule, do: Process.send_after(self(), :tick, 2000)

  def changed do
    if pid = Process.whereis(__MODULE__), do: send(pid, :changed)
    :ok
  end

  def handle_info(:changed, state) do
    unless Process.get(:pending_refresh) do
      Process.put(:pending_refresh, Process.send_after(self(), :broadcast, 120))
    end

    {:noreply, state}
  end

  def handle_info(:broadcast, {bus, _} = state) do
    Process.delete(:pending_refresh)
    :ets.delete_all_objects(__MODULE__)
    Phoenix.PubSub.broadcast(bus, "kiqside:refresh", :refresh)
    {:noreply, state}
  end

  def handle_info(:tick, {bus, _} = state) do
    :ets.delete_all_objects(__MODULE__)

    :ets.select_delete(:ks_drafts, [
      {{:_, :"$1", :_}, [{:<, :"$1", System.monotonic_time(:second)}], [true]}
    ])

    Phoenix.PubSub.local_broadcast(bus, "kiqside:refresh", :refresh)
    schedule()
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _, reason}, {bus, loads}) do
    case Map.pop(loads, ref) do
      {nil, _} ->
        {:noreply, {bus, loads}}

      {{key, clients, timer}, rest} ->
        Process.cancel_timer(timer)

        result =
          case reason do
            {:sample, value} ->
              :ets.insert(__MODULE__, {key, value})
              {:ok, value}

            _ ->
              :unavailable
          end

        Enum.each(clients, &GenServer.reply(&1, result))
        {:noreply, {bus, rest}}
    end
  end

  def handle_info({:expire, ref, pid}, {_, loads} = state) do
    if Map.has_key?(loads, ref), do: Process.exit(pid, :kill)
    {:noreply, state}
  end

  def fetch(key, fun) do
    if Process.whereis(__MODULE__) do
      key = {Kiqside.Tenant.current(), key}

      case :ets.lookup(__MODULE__, key) do
        [{_, v}] ->
          v

        [] ->
          case GenServer.call(__MODULE__, {:load, key, fun}, 15_000) do
            {:ok, v} -> v
            :unavailable -> fallback(key)
          end
      end
    else
      fun.()
    end
  end

  def draft(actor, value) do
    if is_binary(actor) and Process.whereis(__MODULE__) != nil do
      case Application.get_env(:kiqside_web, :drafts) do
        nil -> GenServer.call(__MODULE__, {:draft, {Kiqside.Tenant.current(), actor}, value})
        store -> store.draft(actor, value)
      end
    end
  end

  def handle_call({:draft, key, :read}, _, bus) do
    result =
      case :ets.lookup(:ks_drafts, key) do
        [{_, _, value}] -> value
        [] -> nil
      end

    {:reply, result, bus}
  end

  def handle_call({:draft, key, value}, _, bus) do
    if value == nil,
      do: :ets.delete(:ks_drafts, key),
      else: :ets.insert(:ks_drafts, {key, System.monotonic_time(:second) + 3600, value})

    {:reply, :ok, bus}
  end

  def handle_call({:load, key, fun}, from, {bus, loads} = state) do
    case :ets.lookup(__MODULE__, key) do
      [{_, value}] -> {:reply, {:ok, value}, state}
      [] -> {:noreply, {bus, load(loads, key, from, fun)}}
    end
  end

  defp load(loads, {tenant, _} = key, from, fun) do
    case Enum.find(loads, fn {_, {k, _, _}} -> k == key end) do
      {ref, {_, clients, timer}} ->
        Map.put(loads, ref, {key, [from | clients], timer})

      nil when map_size(loads) < 64 ->
        {pid, ref} =
          spawn_monitor(fn ->
            value = if tenant, do: Kiqside.Tenant.run(tenant, fun), else: fun.()
            exit({:sample, value})
          end)

        timer = Process.send_after(self(), {:expire, ref, pid}, 10_000)
        Map.put(loads, ref, {key, [from], timer})

      nil ->
        GenServer.reply(from, :unavailable)
        loads
    end
  end

  defp fallback({_, :stats}), do: nil
  defp fallback({_, :snapshot}), do: %{active: [], audit: [], redis_bytes: nil}
  defp fallback({_, {:recorded, _, _}}), do: :unavailable
  defp fallback(_), do: []
end
