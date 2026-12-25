defmodule Kiqside.Recovery do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(nil), do: {:ok, nil, 0}
  @impl true
  def handle_info(:timeout, nil) do
    recover()
    {:noreply, nil, 1000}
  end

  @external_resource Path.expand("../../priv/lua/recover.lua", __DIR__)
  @recover File.read!(hd(@external_resource))
  def recover,
    do:
      Adapter.eval(@recover, ~w(active expires dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10000)
      ])
end
