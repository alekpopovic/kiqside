if Code.ensure_loaded?(OpenTelemetry.Tracer) do
  defmodule Kiqside.Tracing do
    @moduledoc "Optional OpenTelemetry consumer spans. Add to the middleware list."
    @behaviour Kiqside.Middleware
    require OpenTelemetry.Tracer, as: Tracer
    def inject, do: Map.new(:otel_propagator_text_map.inject(:otel_propagator_trace_context, []))
    @impl true
    def call(job, next) do
      carrier = Map.to_list(job.trace_context || %{})
      token = :otel_propagator_text_map.extract(:otel_propagator_trace_context, carrier)

      try do
        run(job, next)
      after
        OpenTelemetry.Ctx.detach(token)
      end
    end

    defp run(job, next) do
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
