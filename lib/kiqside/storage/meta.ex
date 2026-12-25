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

  defp fetch(k) do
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
