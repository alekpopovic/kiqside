defmodule Kiqside.Move do
  @moduledoc "Move a ready job to the front or back of a configured queue. Concurrent reservations win without being cancelled."
  alias Kiqside.{Codec, Config, Job, Storage}
  alias Kiqside.Storage.Adapter

  @script Adapter.script("""
          local raw=redis.call('HGET',KEYS[1],ARGV[1])
          if raw~=ARGV[2] then return 0 end
          local kind=redis.call('TYPE',KEYS[3]).ok
          if kind~='none' and kind~='list' then return redis.error_reply('WRONGTYPE queue') end
          if redis.call('LREM',KEYS[2],1,ARGV[1])==0 then return 0 end
          redis.call('HSET',KEYS[1],ARGV[1],ARGV[3])
          redis.call(ARGV[4],KEYS[3],ARGV[1])
          return 1
          """)
  def run(id, queue, position) when position in [:front, :back] and is_binary(id) do
    q = to_string(queue)

    if q in Config.queues(),
      do: transfer(Storage.backend(), id, q, position),
      else: {:error, :unknown_queue}
  end

  defp transfer(Storage.RedisBackend, id, q, position) do
    ref = "@" <> id

    with {:ok, old} when is_binary(old) <- Adapter.command(["HGET", Config.key("jobs"), ref]),
         {:ok, j} <- Job.decode(old),
         {:ok, raw} <- Codec.encode(%{j | queue: q}) do
      op = if position == :front, do: "RPUSH", else: "LPUSH"
      Adapter.eval(@script, ["jobs", "queue:" <> j.queue, "queue:" <> q], [ref, old, raw, op])
    else
      {:ok, nil} -> {:ok, 0}
      error -> error
    end
  end

  defp transfer(b, id, q, position), do: b.move(id, q, position)

  def encode(raw, q) do
    with {:ok, j} <- Job.decode(raw), do: Codec.encode(%{j | queue: q})
  end
end
