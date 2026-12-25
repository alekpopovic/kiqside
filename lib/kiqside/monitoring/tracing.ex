if Code.ensure_loaded?(OpenTelemetry.Tracer) do
  defmodule Kiqside.Tracing do
    @moduledoc "Optional OpenTelemetry consumer spans. Add to the middleware list."
    @behaviour Kiqside.Middleware
    require OpenTelemetry.Tracer, as: Tracer
    @impl true
    def call(job, next) do
      Tracer.with_span "kiqside.perform", %{
        kind: :consumer,
        attributes: %{
          "job.id" => job.id,
          "job.queue" => job.queue,
          "job.worker" => inspect(job.worker)
        }
      } do
        result = next.(job)
        if match?({:error, _}, result), do: Tracer.set_status(:error, "Job failed")
        result
      end
    end
  end
end
