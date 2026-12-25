defmodule Kiqside.Client do
  @moduledoc false
  alias Kiqside.Job
  alias Kiqside.Storage.Redis

  def enqueue(worker, args, opts \\ []), do: submit(worker, args, opts, nil)
  def enqueue_in(worker, args, seconds, opts \\ [])

  def enqueue_in(worker, args, seconds, opts) when is_integer(seconds) and seconds >= 0,
    do: submit(worker, args, opts, System.system_time(:millisecond) / 1000 + seconds)

  def enqueue_in(_, _, _, _), do: {:error, :invalid_delay}

  def cron(worker, args, opts, slot),
    do: submit(worker, args, Keyword.put(opts, :unique_for, 120), nil, slot)

  @insert """
  if tonumber(ARGV[3])>0 and redis.call('EXISTS',KEYS[3])==1 then return 0 end
  if ARGV[2]=='' then
    redis.call('LPUSH',KEYS[1],ARGV[1])
  else
    redis.call('ZADD',KEYS[2],ARGV[2],ARGV[1])
  end
  if tonumber(ARGV[3])>0 then redis.call('SET',KEYS[3],'1','EX',ARGV[3]) end
  return 1
  """
  defp submit(worker, args, opts, at, slot \\ nil) do
    with {:ok, job} <- Job.build(worker, args, opts),
         job = %{job | scheduled_at: at},
         {:ok, json} <- Jason.encode(job),
         {:ok, 1} <-
           Redis.eval(@insert, ["queue:#{job.queue}", "schedule", slot || unique(job)], [
             json,
             at || "",
             job.unique_for
           ]) do
      Kiqside.Telemetry.emit(:enqueue, job)
      {:ok, job}
    else
      {:ok, 0} -> {:error, :duplicate}
      error -> error
    end
  end

  defp unique(%{unique_for: 0}), do: "unused"

  defp unique(job) do
    identity = Jason.encode!([job.worker, job.queue, job.args])
    "unique:" <> Base.encode16(:crypto.hash(:sha256, identity))
  end

  @bulk """
  local seen={}
  for i=2,#KEYS do
    if tonumber(ARGV[1])>0 and (seen[KEYS[i]] or redis.call('EXISTS',KEYS[i])==1) then return 0 end
    seen[KEYS[i]]=true
  end
  redis.call('LPUSH',KEYS[1],unpack(ARGV,2))
  if tonumber(ARGV[1])>0 then
    for i=2,#KEYS do redis.call('SET',KEYS[i],'1','EX',ARGV[1]) end
  end
  return 1
  """
  def enqueue_bulk(worker, rows, opts) when is_list(rows) and length(rows) in 1..1000 do
    with {:ok, pairs} <- prepare(worker, rows, opts),
         {[job | _] = jobs, json} = pairs |> Enum.reverse() |> Enum.unzip(),
         keys = ["queue:#{job.queue}" | Enum.map(jobs, &unique/1)],
         {:ok, 1} <- Redis.eval(@bulk, keys, [job.unique_for | json]) do
      Enum.each(jobs, &Kiqside.Telemetry.emit(:enqueue, &1))
      {:ok, jobs}
    else
      {:ok, 0} -> {:error, :duplicate}
      error -> error
    end
  end

  def enqueue_bulk(_, _, _), do: {:error, :invalid_batch}

  defp prepare(worker, rows, opts) do
    Enum.reduce_while(rows, {:ok, []}, fn args, {:ok, acc} ->
      with {:ok, job} <- Job.build(worker, args, opts), {:ok, json} <- Jason.encode(job) do
        {:cont, {:ok, [{job, json} | acc]}}
      else
        error -> {:halt, error}
      end
    end)
  end
end
