defmodule Kiqside.Processor do
  @moduledoc false
  use GenServer
  require Logger
  alias Kiqside.Config
  alias Kiqside.Job
  alias Kiqside.Storage.Redis

  alias Kiqside.Storage.Reservations
  def start_link(queues), do: GenServer.start_link(__MODULE__, queues)
  @impl true
  def init(queues) do
    send(self(), :work)
    {:ok, queues}
  end

  @impl true
  def handle_info(:work, queues) do
    process_scheduled_jobs()

    delay =
      case Reservations.reserve(queues) do
        {:ok, token, raw} ->
          result = execute(raw)

          case Reservations.finish(token, result) do
            {:ok, 1} -> :ok
            _ -> Logger.warning("Job completion could not be confirmed")
          end

          0

        {:ok, nil} ->
          100

        {:error, _} ->
          1000
      end

    Process.send_after(self(), :work, delay)
    {:noreply, queues}
  end

  defp execute(raw) do
    case Job.decode(raw) do
      {:ok, job} -> run(job)
      _ -> {:dead, raw}
    end
  end

  defp run(job) do
    case job.worker.perform(job.args) do
      :ok -> :ok
      _ -> retry(job)
    end
  rescue
    _ -> retry(job)
  end

  defp retry(%{retry_count: n, max_retries: max} = job) when n < max do
    {:schedule,
     %{job | retry_count: n + 1, scheduled_at: System.system_time(:second) + (n + 1) * (n + 1)}}
  end

  defp retry(job), do: {:dead, Jason.encode!(job)}

  defp process_scheduled_jobs do
    now = DateTime.utc_now() |> DateTime.to_unix()

    case Redis.command([
           "ZRANGEBYSCORE",
           Config.key("schedule"),
           "-inf",
           now,
           "LIMIT",
           "0",
           "1"
         ]) do
      {:ok, [job_json]} ->
        case Redis.command(["ZREM", Config.key("schedule"), job_json]) do
          {:ok, 1} ->
            promote(job_json)

          _ ->
            :ok
        end

      _ ->
        :ok
    end
  end

  defp promote(job_json) do
    case Job.decode(job_json) do
      {:ok, job} ->
        queue_key = Config.key("queue:#{job.queue}")
        Redis.command(["LPUSH", queue_key, job_json])

      {:error, _} ->
        Logger.error("Failed to decode scheduled job")
    end
  end
end
