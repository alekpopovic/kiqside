defmodule Kiqside.Worker do
  @moduledoc "Use this behaviour to define perform/1 and default job options. Arguments must round-trip through JSON."
  @doc "Increasing reservation number within a namespace. External stores must reject older numbers."
  def fence, do: Process.get(:kiqside_fence)

  @callback perform(args :: list()) ::
              :ok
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
