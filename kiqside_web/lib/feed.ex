defmodule Kiqside.Web.Feed do
  @moduledoc "Optional shared dashboard reads. Start after the host PubSub."
  use GenServer
  def start_link(bus), do: GenServer.start_link(__MODULE__, bus, name: __MODULE__)

  def init(bus) do
    :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])
    :ets.new(:ks_drafts, [:named_table, :private])
    schedule()
    {:ok, bus}
  end

  defp schedule, do: Process.send_after(self(), :tick, 2000)

  def handle_info(:tick, bus) do
    :ets.delete_all_objects(__MODULE__)

    :ets.select_delete(:ks_drafts, [
      {{:_, :"$1", :_}, [{:<, :"$1", System.monotonic_time(:second)}], [true]}
    ])

    Phoenix.PubSub.local_broadcast(bus, "kiqside:refresh", :refresh)
    schedule()
    {:noreply, bus}
  end

  def fetch(key, fun) do
    if Process.whereis(__MODULE__) do
      key = {Kiqside.Tenant.current(), key}

      case :ets.lookup(__MODULE__, key) do
        [{_, v}] -> v
        [] -> GenServer.call(__MODULE__, {:load, key, fun}, 15_000)
      end
    else
      fun.()
    end
  end

  def draft(actor, value) do
    if is_binary(actor) and Process.whereis(__MODULE__) != nil do
      GenServer.call(__MODULE__, {:draft, {Kiqside.Tenant.current(), actor}, value})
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

  def handle_call({:load, {tenant, _} = key, fun}, _, bus) do
    value =
      case :ets.lookup(__MODULE__, key) do
        [{_, v}] ->
          v

        [] ->
          v = if tenant, do: Kiqside.Tenant.run(tenant, fun), else: fun.()
          :ets.insert(__MODULE__, {key, v})
          v
      end

    {:reply, value, bus}
  end
end
