defmodule Kiqside.Client do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Job
  alias Kiqside.Storage.Redis

  def enqueue(worker, args, opts \\ []), do: submit(worker, args, opts, nil)
  def enqueue_in(worker, args, seconds, opts \\ [])

  def enqueue_in(worker, args, seconds, opts) when is_integer(seconds) and seconds >= 0,
    do: submit(worker, args, opts, System.system_time(:millisecond) / 1000 + seconds)

  def enqueue_in(_, _, _, _), do: {:error, :invalid_delay}

  defp submit(worker, args, opts, at) do
    with {:ok, job} <- Job.build(worker, args, opts),
         job = %{job | scheduled_at: at},
         {:ok, json} <- Jason.encode(job),
         cmd =
           if(at,
             do: ["ZADD", Config.key("schedule"), at, json],
             else: ["LPUSH", Config.key("queue:#{job.queue}"), json]
           ),
         {:ok, _} <- Redis.command(cmd),
         do: submitted(job)
  end

  defp submitted(job) do
    Kiqside.Telemetry.emit(:enqueue, job)
    {:ok, job}
  end
end
