if Code.ensure_loaded?(OpenTelemetry.Tracer) do
  defmodule Kiqside.Tracing do
    @moduledoc "Optional OpenTelemetry consumer spans. Add to the middleware list."
    @behaviour Kiqside.Middleware
    require OpenTelemetry.Tracer, as: Tracer
    def inject, do: Map.new(:otel_propagator_text_map.inject(:otel_propagator_trace_context, []))

    def workflow(id, operation, previous, fun) do
      carrier =
        case previous do
          [%{"raw" => raw} | _] when is_binary(raw) ->
            case Jason.decode(raw) do
              {:ok, %{"trace_context" => ctx}} when is_map(ctx) -> Map.to_list(ctx)
              _ -> []
            end

          _ ->
            []
        end

      restore = attach(carrier)

      try do
        Tracer.with_span "kiqside.workflow." <> operation, %{
          kind: :producer,
          attributes: %{"workflow.id" => id, "workflow.operation" => operation}
        } do
          result = fun.()

          if match?({:error, _}, result),
            do: Tracer.set_status(:error, "Workflow submission failed")

          result
        end
      after
        restore.()
      end
    end

    defp attach([]), do: fn -> :ok end

    defp attach(carrier) do
      token = :otel_propagator_text_map.extract(:otel_propagator_trace_context, carrier)
      fn -> OpenTelemetry.Ctx.detach(token) end
    end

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
          "job.worker" => inspect(job.worker),
          "job.retry_count" => job.retry_count,
          "workflow.id" => job.workflow_id || "",
          "workflow.step" => job.workflow_step || "",
          "workflow.dependencies" => length(job.depends_on)
        }
      } do
        result = next.(job)
        if match?({:error, _}, result), do: Tracer.set_status(:error, "Job failed")
        result
      end
    end
  end
end
