defmodule Kiqside.Recovery do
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
    recover()
    {:noreply, nil, 1000}
  end

  @external_resource Path.expand("../../../priv/lua/recover.lua", __DIR__)
  @recover Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def recover,
    do:
      Adapter.eval(@recover, ~w(active expires dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10_000)
      ])
end
