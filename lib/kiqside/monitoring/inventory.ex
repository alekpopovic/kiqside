defmodule Kiqside.Inventory do
  @moduledoc "Bounded, argument-free inspection of queued, scheduled and dead jobs."
  alias Kiqside.{Config, Storage}
  alias Kiqside.Storage.Adapter

  @scheduled Adapter.script("""
             local ids=redis.call('ZRANGE',KEYS[1],ARGV[1],tonumber(ARGV[1])+99)
             for i,id in ipairs(ids) do ids[i]=redis.call('HGET',KEYS[2],id) or id end
             return ids
             """)
  @ready Adapter.script("""
         local rows={}
         local skip=tonumber(ARGV[1])
         for i=2,#KEYS do
           local n=redis.call('LLEN',KEYS[i])
           if skip<n then
             local batch=redis.call('LRANGE',KEYS[i],math.max(0,n-skip-(100-#rows)),n-skip-1)
             for j=#batch,1,-1 do
               local id=batch[j]
             rows[#rows+1]=redis.call('HGET',KEYS[1],id) or id
             if #rows>=100 then return rows end
             end
           end
           skip=math.max(0,skip-n)
         end
         return rows
         """)

  def list(kind), do: list(kind, 0)

  def list(kind, page) do
    with {:ok, jobs, _} <- page(kind, page), do: {:ok, jobs}
  end

  @doc "Return a redacted page and whether the raw store page was full, including invalid records."
  def page(kind, page) when kind in [:dead, :scheduled, :ready] and page in 0..10_000 do
    with {:ok, rows} <- load(Storage.backend(), kind, page * 100) do
      {:ok, redact(rows), length(rows) == 100 and page < 10_000}
    end
  end

  def page(_, _), do: {:error, :invalid_page}

  @dead_page Adapter.script("""
               local first=0
               if ARGV[1]=='1' then
                 first=redis.call('LPOS',KEYS[1],ARGV[2])
                 if not first then return {} end
               end
               return redis.call('LRANGE',KEYS[1],first,first+100)
             """)

  @doc false
  def dead_page(anchor) do
    with {:ok, rows} <- dead_rows(Storage.backend(), anchor) do
      {batch, rest} = Enum.split(rows, 100)
      next = List.first(rest)
      {:ok, redact(batch), if(next != anchor, do: next)}
    end
  end

  defp dead_rows(Storage.RedisBackend, anchor),
    do: Adapter.eval(@dead_page, ["dead"], [if(anchor, do: 1, else: 0), anchor || ""])

  defp dead_rows(b, anchor), do: b.metadata({:dead_page, anchor})

  defp redact(rows) do
    for raw <- rows,
        {:ok, %{"id" => id} = j} when is_binary(id) <- [Jason.decode(raw)] do
      Map.take(
        j,
        ~w(id worker queue created_at scheduled_at failed_at error_category retry_count workflow_id)
      )
    end
  end

  defp load(Storage.RedisBackend, :dead, offset),
    do: Adapter.command(["LRANGE", Config.key("dead"), offset, offset + 99])

  defp load(Storage.RedisBackend, :scheduled, offset),
    do: Adapter.eval(@scheduled, ["schedule", "jobs"], [offset])

  defp load(Storage.RedisBackend, :ready, offset),
    do: Adapter.eval(@ready, ["jobs" | Enum.map(Config.queues(), &("queue:" <> &1))], [offset])

  defp load(b, kind, offset), do: b.inventory(kind, offset)
end
