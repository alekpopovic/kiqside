defmodule Kiqside.Control do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Job
  alias Kiqside.Storage.Adapter

  def cancel(id) when is_binary(id) do
    queues = Enum.map(Config.queues(), &"queue:#{&1}")

    Enum.reduce_while(["schedule" | queues], {:error, :not_found}, fn key, _ ->
      case find(key, id, 0) do
        {:ok, raw} -> {:halt, remove(key, raw, id)}
        {:error, :not_found} = missing -> {:cont, missing}
        error -> {:halt, error}
      end
    end)
  end

  @cancel """
  local removed
  if KEYS[1]==KEYS[3] then removed=redis.call('ZREM',KEYS[1],ARGV[1])
  else removed=redis.call('LREM',KEYS[1],1,ARGV[1]) end
  if removed==1 then redis.call('SET',KEYS[2],'cancelled','EX',ARGV[2]) end
  return removed
  """
  defp remove(key, raw, id),
    do:
      Adapter.eval(@cancel, [key, "result:#{id}", "schedule"], [
        raw,
        Config.get(:result_ttl, 86_400)
      ])

  @replay """
  if not redis.call('LPOS',KEYS[1],ARGV[1]) then return 0 end
  redis.call('DEL',KEYS[3])
  redis.call('LPUSH',KEYS[2],ARGV[2])
  return redis.call('LREM',KEYS[1],1,ARGV[1])
  """
  def retry_dead(id) when is_binary(id) do
    with {:ok, raw} <- find("dead", id, 0),
         {:ok, job} <- Job.decode(raw) do
      updated = %{
        job
        | retry_count: 0,
          last_error: nil,
          failed_at: nil,
          started_at: nil,
          scheduled_at: nil
      }

      Adapter.eval(@replay, ["dead", "queue:#{job.queue}", "result:#{id}"], [
        raw,
        Jason.encode!(updated)
      ])
    end
  end

  defp find(key, id, offset) do
    cmd = if key == "schedule", do: "ZRANGE", else: "LRANGE"

    with {:ok, rows} <- Adapter.command([cmd, Config.key(key), offset, offset + 99]) do
      case Enum.find(rows, &match?({:ok, %{"id" => ^id}}, Jason.decode(&1))) do
        nil when length(rows) == 100 -> find(key, id, offset + 100)
        nil -> {:error, :not_found}
        raw -> {:ok, raw}
      end
    end
  end
end
