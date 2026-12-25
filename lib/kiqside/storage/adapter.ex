defmodule Kiqside.Storage.Adapter do
  @moduledoc "Redis-compatible command transport. Configure with the :adapter application key before startup."
  alias Kiqside.Config
  alias Kiqside.Storage.Redis
  @callback children() :: list()
  @callback command(list()) :: {:ok, term()} | {:error, term()}

  defp adapter, do: Config.get(:adapter, Redis)
  def children, do: adapter().children()
  def command(cmd), do: adapter().command(cmd)

  def eval(script, keys, args) do
    command(["EVAL", script, length(keys)] ++ Enum.map(keys, &Config.key/1) ++ args)
  end
end
