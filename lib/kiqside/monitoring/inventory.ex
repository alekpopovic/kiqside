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

  # A negative list index survives prepends and removals before the cursor.
  # Search only if the tail changed between two scans.
  @dead_page Adapter.script("""
               local size=redis.call('LLEN',KEYS[1])
               local first=0
               if ARGV[1]~='' then
                 first=size+tonumber(ARGV[1])
                 if first<0 or redis.call('LINDEX',KEYS[1],first)~=ARGV[2] then
                   first=redis.call('LPOS',KEYS[1],ARGV[2])
                   if not first then return {0,{}} end
                 end
               end
               return {first+100-size,redis.call('LRANGE',KEYS[1],first,first+100)}
             """)

  @doc false
  def dead_page(anchor) do
    case Storage.backend() do
      Storage.RedisBackend ->
        redis_page(anchor)

      Storage.Postgres ->
        postgres_page(anchor)

      backend ->
        portable_page(backend, anchor)
    end
  end

  defp portable_page(backend, anchor) do
    with {:ok, rows} <- backend.metadata({:dead_page, anchor}) do
      {batch, rest} = Enum.split(rows, 100)
      next = List.first(rest)
      {:ok, redact(batch), if(next != anchor, do: next)}
    end
  end

  defp redis_page(anchor) do
    {offset, raw} =
      case anchor do
        nil -> {"", ""}
        {index, payload} -> {index, payload}
        payload -> {0, payload}
      end

    with {:ok, [index, rows]} <- Adapter.eval(@dead_page, ["dead"], [offset, raw]) do
      {batch, rest} = Enum.split(rows, 100)
      next = if rest != [], do: {index, hd(rest)}
      {:ok, redact(batch), if(next != anchor, do: next)}
    end
  end

  defp postgres_page(anchor) do
    backend = Storage.backend()

    with {:ok, rows} <- backend.metadata({:dead_positions, anchor}) do
      {batch, rest} = Enum.split(rows, 100)

      next =
        case rest do
          [[pos, _]] -> pos
          [] -> nil
        end

      {:ok, redact(Enum.map(batch, &List.last/1)), next}
    end
  end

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
