defmodule Kiqside do
  @moduledoc "Redis-backed background jobs."
  @type enqueue_result :: {:ok, Kiqside.Job.t()} | {:error, term()}
  @spec enqueue(module(), list()) :: enqueue_result()
  @spec enqueue(module(), list(), keyword()) :: enqueue_result()
  defdelegate enqueue(worker, args, opts \\ []), to: Kiqside.Client
  @spec enqueue_in(module(), list(), non_neg_integer()) :: enqueue_result()
  @spec enqueue_in(module(), list(), non_neg_integer(), keyword()) :: enqueue_result()
  defdelegate enqueue_in(worker, args, delay_seconds, opts \\ []), to: Kiqside.Client
  defdelegate enqueue_bulk(worker, rows, opts \\ []), to: Kiqside.Client
  defdelegate pause(queue), to: Kiqside.Queues
  defdelegate resume(queue), to: Kiqside.Queues
  defdelegate stats(), to: Kiqside.Queues
  defdelegate cancel(id), to: Kiqside.Control
  defdelegate retry_dead(id), to: Kiqside.Control
  defdelegate enqueue_batch(worker, rows, callback, opts \\ []), to: Kiqside.Client
end
