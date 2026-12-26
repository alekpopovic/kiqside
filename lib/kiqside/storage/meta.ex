defmodule Kiqside.Storage.Meta do
  @moduledoc "Tenant-scoped JSON records with compare-and-swap updates."
  alias Kiqside.{Config, Storage}
  alias Kiqside.Storage.Adapter

  @cas Adapter.script("""
       local old=redis.call('HGET',KEYS[1],ARGV[1]) or ''
       if old~=ARGV[2] then return 0 end
       redis.call('HSET',KEYS[1],ARGV[1],ARGV[3])
       return 1
       """)
  def read(k, default) do
    with {:ok, v} <- fetch(k), do: {:ok, if(v, do: Jason.decode!(v), else: default)}
  end

  def update(k, default, f, attempts \\ 10)
  def update(_, _, _, 0), do: {:error, :conflict}

  def update(k, default, f, n) do
    with {:ok, old} <- fetch(k),
         {:ok, next} <- f.(if(old, do: Jason.decode!(old), else: default)),
         {:ok, encoded} <- Jason.encode(next) do
      case replace(k, old, encoded) do
        {:ok, 1} -> {:ok, next}
        {:ok, 0} -> update(k, default, f, n - 1)
        error -> error
      end
    end
  end

  @doc "Stream workflow keys in storage pages. Redis scans can yield duplicates during changes."
  def flow_keys do
    Stream.resource(fn -> nil end, &page/1, fn _ -> :ok end)
  end

  defp page(:done), do: {:halt, :done}

  defp page(cursor) do
    case scan(Storage.backend(), cursor) do
      {:ok, keys, next} -> {keys, next}
      {:error, reason} -> raise "Workflow scan failed: #{inspect(reason)}"
    end
  end

  defp scan(Storage.RedisBackend, cursor) do
    with {:ok, [next, entries]} <-
           Adapter.command([
             "HSCAN",
             Config.key("meta"),
             cursor || "0",
             "MATCH",
             "flow:*",
             "COUNT",
             50
           ]) do
      {:ok, Enum.take_every(entries, 2), if(next == "0", do: :done, else: next)}
    end
  end

  defp scan(backend, cursor), do: backend.metadata({:flows, cursor})

  def fetch_pair(a, b) do
    if Storage.backend() == Storage.RedisBackend do
      Adapter.command(["HMGET", Config.key("meta"), a, b])
    else
      with {:ok, x} <- fetch(a), {:ok, y} <- fetch(b), do: {:ok, [x, y]}
    end
  end

  @doc false
  def delete(k) do
    case Storage.backend() do
      Storage.RedisBackend -> Adapter.command(["HDEL", Config.key("meta"), k])
      backend -> backend.metadata({:delete, k})
    end
  end

  def fetch(k) do
    case Storage.backend() do
      Storage.RedisBackend -> Adapter.command(["HGET", Config.key("meta"), k])
      backend -> backend.metadata({:get, k})
    end
  end

  defp replace(k, old, v) do
    case Storage.backend() do
      Storage.RedisBackend -> Adapter.eval(@cas, ["meta"], [k, old || "", v])
      backend -> backend.metadata({:put, k, old, v})
    end
  end
end
