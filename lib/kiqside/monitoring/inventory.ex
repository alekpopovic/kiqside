defmodule Kiqside.Inventory do
  @moduledoc "Bounded, argument-free inspection of queued, scheduled and dead jobs."
  alias Kiqside.{Config, Storage}
  alias Kiqside.Storage.Adapter

  @scheduled Adapter.script("""
             local ids=redis.call('ZRANGE',KEYS[1],0,99)
             for i,id in ipairs(ids) do ids[i]=redis.call('HGET',KEYS[2],id) or id end
             return ids
             """)
  @ready Adapter.script("""
         local rows={}
         for i=2,#KEYS do
           for _,id in ipairs(redis.call('LRANGE',KEYS[i],-100,-1)) do
             rows[#rows+1]=redis.call('HGET',KEYS[1],id) or id
             if #rows>=100 then return rows end
           end
         end
         return rows
         """)

  def list(kind) when kind in [:dead, :scheduled, :ready] do
    with {:ok, rows} <- load(Storage.backend(), kind) do
      {:ok,
       for(
         raw <- rows,
         {:ok, %{"id" => _} = j} <- [Jason.decode(raw)],
         do:
           Map.take(
             j,
             ~w(id worker queue created_at scheduled_at failed_at error_category retry_count workflow_id)
           )
       )}
    end
  end

  defp load(Storage.RedisBackend, :dead),
    do: Adapter.command(["LRANGE", Config.key("dead"), 0, 99])

  defp load(Storage.RedisBackend, :scheduled),
    do: Adapter.eval(@scheduled, ["schedule", "jobs"], [])

  defp load(Storage.RedisBackend, :ready),
    do: Adapter.eval(@ready, ["jobs" | Enum.map(Config.queues(), &("queue:" <> &1))], [])

  defp load(b, :dead), do: b.dead()
  defp load(b, kind), do: b.inventory(kind)
end
