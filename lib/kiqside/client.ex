defmodule Kiqside.Client do
  @moduledoc false
  alias Kiqside.Job
  alias Kiqside.Storage.Adapter

  def enqueue(worker, args, opts \\ []), do: submit(worker, args, opts, nil)

  def enqueue_at(worker, args, %DateTime{} = at, opts),
    do: submit(worker, args, opts, DateTime.to_unix(at, :millisecond) / 1000)

  def enqueue_at(_, _, _, _), do: {:error, :invalid_datetime}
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
           Kiqside.Testing.dispatch([job], fn ->
             Adapter.eval(@insert, ["queue:#{job.queue}", "schedule", slot || unique(job)], [
               json,
               at || "",
               job.unique_for
             ])
           end) do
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
  for i=1,#KEYS,2 do
    local key=KEYS[i+1]
    if tonumber(ARGV[i])>0 and (seen[key] or redis.call('EXISTS',key)==1) then return 0 end
    seen[key]=true
  end
  for i=1,#KEYS,2 do
    redis.call('LPUSH',KEYS[i],ARGV[i+1])
    if tonumber(ARGV[i])>0 then redis.call('SET',KEYS[i+1],'1','EX',ARGV[i]) end
  end
  return 1
  """
  def enqueue_bulk(worker, rows, opts), do: enqueue_batch(worker, rows, nil, opts)

  def enqueue_batch(worker, rows, callback, opts)
      when is_list(rows) and length(rows) in 1..1000 do
    with {:ok, pairs} <- prepare(worker, rows, opts),
         {:ok, all} <- append_callback(pairs, callback),
         keys = Enum.flat_map(all, fn {job, _} -> ["queue:#{job.queue}", unique(job)] end),
         args = Enum.flat_map(all, fn {job, json} -> [job.unique_for, json] end),
         {:ok, 1} <-
           Kiqside.Testing.dispatch(Enum.map(all, &elem(&1, 0)), fn ->
             Adapter.eval(@bulk, keys, args)
           end) do
      jobs = Enum.map(all, &elem(&1, 0))
      Enum.each(jobs, &Kiqside.Telemetry.emit(:enqueue, &1))
      {:ok, jobs}
    else
      {:ok, 0} -> {:error, :duplicate}
      error -> error
    end
  end

  def enqueue_batch(_, _, _, _), do: {:error, :invalid_batch}
  defp append_callback(pairs, nil), do: {:ok, Enum.reverse(pairs)}

  defp append_callback(pairs, {worker, args}) do
    ids = Enum.map(pairs, fn {j, _} -> j.id end)

    with {:ok, callback} <- prepare(worker, [args], depends_on: ids),
         do: {:ok, Enum.reverse(pairs, callback)}
  end

  defp append_callback(_, _), do: {:error, :invalid_callback}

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
