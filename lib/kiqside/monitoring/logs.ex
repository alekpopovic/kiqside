defmodule Kiqside.Logs do
  @moduledoc "Structured events without arguments, metadata, errors or worker return values."
  require Logger

  def event(event, job, measurements) do
    if Kiqside.Config.get(:json_logs, false) do
      Logger.info(fn -> Jason.encode!(data(event, job, measurements)) end)
    end
  end

  def data(event, job, m) do
    %{
      event: event,
      job: job.id,
      worker: job.worker,
      queue: job.queue,
      attempt: job.retry_count,
      at: System.system_time(:millisecond),
      duration_us:
        if(m[:duration], do: System.convert_time_unit(m.duration, :native, :microsecond))
    }
  end
end
