defmodule Kiqside.Storage.Adapter do
  @moduledoc "Redis-compatible command transport. Configure with the :adapter application key before startup."
  alias Kiqside.Config
  alias Kiqside.Storage.Redis
  @callback children() :: list()
  @callback command(list()) :: {:ok, term()} | {:error, term()}

  defp adapter, do: Config.get(:adapter, Redis)
  def children, do: adapter().children()

  def command([op | _] = cmd) do
    start = System.monotonic_time()
    result = adapter().command(cmd)

    :telemetry.execute(
      [:kiqside, :redis, :command],
      %{duration: System.monotonic_time() - start},
      %{operation: op, status: elem(result, 0)}
    )

    result
  end

  def eval(script, keys, args) do
    digest = Base.encode16(:crypto.hash(:sha, script), case: :lower)
    tail = [length(keys)] ++ Enum.map(keys, &Config.key/1) ++ args ++ [Config.key("")]

    case command(["EVALSHA", digest | tail]) do
      {:error, %Redix.Error{message: "NOSCRIPT" <> _}} -> command(["EVAL", script | tail])
      result -> result
    end
  end
end
