defmodule Kiqside.Storage.Cluster do
  @moduledoc """
  Redis Cluster transport. Configure all advertised Redis endpoints as :cluster_urls.
  Only configured destinations are eligible for MOVED and ASK redirection.
  """
  @behaviour Kiqside.Storage.Adapter
  alias Kiqside.Config
  @impl true
  def children do
    nodes =
      Enum.map(endpoints(), fn {id, url} ->
        Supervisor.child_spec(
          {Redix,
           {url,
            [
              socket_opts: Config.get(:socket_opts, []),
              name: via(id),
              timeout: Config.get(:connect_timeout, 5000)
            ]}},
          id: {Redix, id}
        )
      end)

    [{Registry, keys: :unique, name: Kiqside.ClusterPool} | nodes]
  end

  defp via(id), do: {:via, Registry, {Kiqside.ClusterPool, id}}

  defp endpoints do
    case Config.get(:cluster_urls, []) do
      [] ->
        raise ArgumentError, "cluster_urls must list all Redis nodes"

      urls ->
        Enum.map(urls, fn url ->
          %URI{host: host, port: port} = URI.parse(url)
          {"#{host}:#{port || 6379}", url}
        end)
    end
  end

  @impl true
  def command(cmd) do
    destinations = Enum.map(endpoints(), &elem(&1, 0))
    key = {__MODULE__, Config.key("")}
    first = Process.get(key, hd(destinations))

    case route(cmd, first, destinations, key, 3) do
      {:error, %Redix.ConnectionError{}} = failure ->
        Process.put(
          key,
          Enum.at(
            destinations,
            rem(Enum.find_index(destinations, fn n -> n == first end) + 1, length(destinations))
          )
        )

        failure

      result ->
        result
    end
  catch
    :exit, reason -> {:error, {:connection_exit, reason}}
  end

  defp route(_, _, _, _, 0), do: {:error, :too_many_redirects}

  defp route(cmd, node, nodes, key, remaining) do
    opts = [timeout: Config.get(:command_timeout, 5000)]

    case Redix.command(via(node), cmd, opts) do
      {:error, %Redix.Error{message: message}} = error ->
        case String.split(message, " ") do
          ["MOVED", _, target] ->
            moved(cmd, target, nodes, key, remaining)

          ["ASK", _, target] ->
            ask(cmd, target, nodes, opts)

          _ ->
            error
        end

      result ->
        result
    end
  end

  defp moved(cmd, target, nodes, key, remaining) do
    if target in nodes do
      Process.put(key, target)
      route(cmd, target, nodes, key, remaining - 1)
    else
      {:error, :unknown_cluster_endpoint}
    end
  end

  defp ask(cmd, target, nodes, opts) do
    if target in nodes do
      case Redix.pipeline(via(target), [["ASKING"], cmd], opts) do
        {:ok, ["OK", %Redix.Error{} = error]} -> {:error, error}
        {:ok, ["OK", result]} -> {:ok, result}
        {:ok, _} -> {:error, :ask_failed}
        error -> error
      end
    else
      {:error, :unknown_cluster_endpoint}
    end
  end
end
