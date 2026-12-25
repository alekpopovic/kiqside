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

  def connection(id), do: Supervisor.child_spec({Redix, options(id)}, id: {Redix, id})

  def options(id) do
    opts = [
      name: via(id),
      timeout: Config.get(:connect_timeout, 5000),
      backoff_initial: Config.get(:backoff_initial, 250),
      backoff_max: Config.get(:backoff_max, 10_000),
      socket_opts: Config.get(:socket_opts, [])
    ]

    case Config.get(:sentinel, nil) do
      nil ->
        {Config.url(), opts}

      sentinel ->
        [sentinel: sentinel] ++
          Keyword.take(Config.get(:primary_options, []), [:password, :username, :database, :ssl]) ++
          opts
    end
  end

  defp size, do: Config.count!(Config.get(:pool_size, 4))
  defp via(id), do: {:via, Registry, {Kiqside.Connections, id}}
  @impl true
  def command(cmd) do
    id = rem(:erlang.unique_integer([:positive, :monotonic]), size()) + 1

    case Breaker.call(id, fn -> command(cmd, id) end) do
      {:error, :circuit_open} -> alternate(cmd, id)
      result -> result
    end
  end

  defp attempt(cmd, id), do: Breaker.call(id, fn -> command(cmd, id) end)

  defp alternate(cmd, id) do
    Enum.reduce_while(1..size(), {:error, :circuit_open}, fn i, acc ->
      case i == id || attempt(cmd, i) do
        true -> {:cont, acc}
        {:error, :circuit_open} -> {:cont, acc}
        result -> {:halt, result}
      end
    end)
  end

  def command(cmd, id) do
    Redix.command(via(id), cmd, timeout: Config.get(:command_timeout, 5000))
  catch
    :exit, {:timeout, _} -> {:error, :timeout}
    :exit, {:redix_exited_during_call, :noproc} -> {:error, :disconnected}
    :exit, {:noproc, _} -> {:error, :disconnected}
    :exit, reason -> {:error, {:connection_exit, reason}}
  end

  def pipeline(commands) do
    id = rem(:erlang.unique_integer([:positive]), size()) + 1

    Breaker.call(id, fn ->
      Redix.pipeline(via(id), commands, timeout: Config.get(:command_timeout, 5000))
    end)
  catch
    :exit, reason -> {:error, {:connection_exit, reason}}
  end
end
