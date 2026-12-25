defmodule Kiqside.Worker do
  @moduledoc "Use this behaviour to define perform/1 and default job options. Arguments must round-trip through JSON."
  @doc "Increasing reservation number within a namespace. External stores must reject older numbers."
  def fence, do: Process.get(:kiqside_fence)

  @callback before_perform(Kiqside.Job.t()) :: :ok | {:error, term()} | {:discard, term()}
  @callback after_perform(Kiqside.Job.t(), term()) :: term()
  @callback on_retry(Kiqside.Job.t(), term()) :: term()
  @callback on_discard(Kiqside.Job.t(), term()) :: term()
  @optional_callbacks before_perform: 1, after_perform: 2, on_retry: 2, on_discard: 2

  def notify(job, hook, result) do
    if function_exported?(job.worker, hook, 2), do: apply(job.worker, hook, [job, result])
    :ok
  catch
    _, _ -> Kiqside.Telemetry.emit(:hook_error, job)
  end

  @callback perform(args :: list()) ::
              :ok
              | {:ok, term()}
              | {:error, term()}
              | {:discard, term()}
              | {:retry, non_neg_integer()}
              | {:snooze, non_neg_integer()}

  defmacro __using__(opts) do
    quote do
      @behaviour Kiqside.Worker
      def __kiqside_options__, do: unquote(opts)

      def enqueue(args, opts \\ []) do
        Kiqside.Client.enqueue(__MODULE__, args, opts)
      end

      def enqueue_bulk(rows, opts \\ []), do: Kiqside.enqueue_bulk(__MODULE__, rows, opts)

      def enqueue_at(args, datetime, opts \\ []),
        do: Kiqside.enqueue_at(__MODULE__, args, datetime, opts)

      def enqueue_in(args, delay_seconds, opts \\ []) do
        Kiqside.Client.enqueue_in(__MODULE__, args, delay_seconds, opts)
      end
    end
  end
end
