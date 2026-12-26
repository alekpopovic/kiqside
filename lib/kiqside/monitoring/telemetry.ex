defmodule Kiqside.Telemetry do
  @moduledoc "Job events include ID, worker, queue and attempt. Duration uses native units."
  def emit(event, job, measurements \\ %{count: 1}) do
    Kiqside.Distributions.observe(event, job, measurements)
    Kiqside.Logs.event(event, job, measurements)
    if event in [:stop, :dead, :reschedule], do: Kiqside.Alerts.outcome(event, job)

    :telemetry.execute(
      [:kiqside, :job, event],
      measurements,
      Map.take(job, [:id, :queue, :worker, :retry_count])
    )
  end
end
