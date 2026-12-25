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

  def script(src), do: {Base.encode16(:crypto.hash(:sha, src), case: :lower), src}
  def eval(src, keys, args) when is_binary(src), do: eval(script(src), keys, args)

  def eval({digest, script}, keys, args) do
    tail = [length(keys)] ++ Enum.map(keys, &Config.key/1) ++ args ++ [Config.key("")]

    case command(["EVALSHA", digest | tail]) do
      {:error, %Redix.Error{message: "NOSCRIPT" <> _}} -> command(["EVAL", script | tail])
      result -> result
    end
  end

  def pipeline(commands) do
    if adapter() == Redis do
      Redis.pipeline(commands)
    else
      Enum.reduce_while(commands, {:ok, []}, &append/2)
    end
  end

  defp append(cmd, {:ok, rows}) do
    case command(cmd) do
      {:ok, v} -> {:cont, {:ok, rows ++ [v]}}
      error -> {:halt, error}
    end
  end
end
