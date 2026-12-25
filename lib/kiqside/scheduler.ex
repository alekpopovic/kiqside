defmodule Kiqside.Scheduler do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(nil), do: {:ok, nil, 0}
  @impl true
  def handle_info(:timeout, nil) do
    delay = if promote() == {:ok, 100}, do: 0, else: 200
    {:noreply, nil, delay}
  end

  @external_resource Path.expand("../../priv/lua/promote.lua", __DIR__)
  @promote File.read!(hd(@external_resource))
  def promote,
    do:
      Adapter.eval(@promote, ~w(schedule dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10000)
      ])
end
