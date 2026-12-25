defmodule Kiqside.Storage.Redis do
  @moduledoc false
  alias Kiqside.Config
  @behaviour Kiqside.Storage.Adapter

  @impl true
  def children do
    pool = for i <- 1..size(), do: connection(i)
    [{Registry, keys: :unique, name: Kiqside.Connections} | pool]
  end

  def connection(id),
    do: Supervisor.child_spec({Redix, {Config.url(), [name: via(id)]}}, id: {Redix, id})

  defp size, do: Config.count!(Config.get(:pool_size, 4))
  defp via(id), do: {:via, Registry, {Kiqside.Connections, id}}
  @impl true
  def command(cmd), do: command(cmd, :rand.uniform(size()))

  def command(cmd, id) do
    Redix.command(via(id), cmd)
  catch
    :exit, _ -> {:error, :disconnected}
  end
end
