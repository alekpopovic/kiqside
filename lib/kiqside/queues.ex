defmodule Kiqside.Queues do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def pause(queue), do: change("SADD", to_string(queue))
  def resume(queue), do: change("SREM", to_string(queue))

  defp change(cmd, queue) do
    if queue in Config.queues() do
      Adapter.command([cmd, Config.key("paused"), Config.key("queue:#{queue}")])
    else
      {:error, :unknown_queue}
    end
  end

  @stats """
  local stats={redis.call('HLEN',KEYS[1]),redis.call('ZCARD',KEYS[2]),redis.call('LLEN',KEYS[3])}
  for i=5,#KEYS do
   table.insert(stats,{redis.call('LLEN',KEYS[i]),redis.call('SISMEMBER',KEYS[4],KEYS[i])})
  end
  return stats
  """
  def stats do
    names = Config.queues()
    keys = ~w(active schedule dead paused) ++ Enum.map(names, &"queue:#{&1}")

    with {:ok, [active, scheduled, dead | rows]} <- Adapter.eval(@stats, keys, []) do
      queues =
        Enum.zip_with(names, rows, fn name, [count, paused] ->
          %{name: name, size: count, paused: paused == 1}
        end)

      {:ok, %{active: active, scheduled: scheduled, dead: dead, queues: queues}}
    end
  end
end
