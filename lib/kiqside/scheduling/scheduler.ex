defmodule Kiqside.Scheduler do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)
    {:ok, nil, 0}
  end

  @impl true
  def handle_info(:timeout, nil) do
    delay = if promote() == {:ok, 100}, do: 0, else: 200
    {:noreply, nil, delay}
  end

  @external_resource Path.expand("../../../priv/lua/promote.lua", __DIR__)
  @promote Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def promote, do: Kiqside.Storage.backend().promote()

  def redis_promote,
    do:
      Adapter.eval(@promote, ~w(schedule dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10_000)
      ])
end
