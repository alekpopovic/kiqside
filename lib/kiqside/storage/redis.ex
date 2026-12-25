defmodule Kiqside.Storage.Redis do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Breaker
  @behaviour Kiqside.Storage.Adapter

  @impl true
  def children do
    pool = for i <- 1..size(), do: connection(i)
    [Breaker, {Registry, keys: :unique, name: Kiqside.Connections} | pool]
  end

  def connection(id),
    do:
      Supervisor.child_spec(
        {Redix,
         {Config.url(),
          [
            name: via(id),
            timeout: Config.get(:connect_timeout, 5000),
            backoff_initial: Config.get(:backoff_initial, 250),
            backoff_max: Config.get(:backoff_max, 10000)
          ]}},
        id: {Redix, id}
      )

  defp size, do: Config.count!(Config.get(:pool_size, 4))
  defp via(id), do: {:via, Registry, {Kiqside.Connections, id}}
  @impl true
  def command(cmd) do
    id = :rand.uniform(size())
    Breaker.call(id, fn -> command(cmd, id) end)
  end

  def command(cmd, id) do
    Redix.command(via(id), cmd, timeout: Config.get(:command_timeout, 5000))
  catch
    :exit, {:timeout, _} -> {:error, :timeout}
    :exit, {:redix_exited_during_call, :noproc} -> {:error, :disconnected}
    :exit, {:noproc, _} -> {:error, :disconnected}
    :exit, reason -> {:error, {:connection_exit, reason}}
  end
end
