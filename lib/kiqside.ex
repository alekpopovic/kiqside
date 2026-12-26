defmodule Kiqside do
  @moduledoc """
  Background jobs with at-least-once execution. Workers must be idempotent.
  Use a distinct namespace for each application and a shared configuration across its nodes.
  """
  alias Kiqside.Job
  @type enqueue_result :: {:ok, Job.t()} | {:error, term()}
  @type bulk_result :: {:ok, [Job.t()]} | {:error, term()}
  @type change :: {:ok, 0 | 1} | {:error, term()}
  @type queue :: atom() | String.t()
  @doc "Enqueue JSON-compatible arguments. Explicit options override worker defaults."
  @spec enqueue(module(), list()) :: enqueue_result()
  @spec enqueue(module(), list(), keyword()) :: enqueue_result()
  defdelegate enqueue(worker, args, opts \\ []), to: Kiqside.Client

  @doc "Keep the first identical submission during the given window in seconds. Later submissions return :coalesced."
  @spec enqueue_coalesced(module(), list(), pos_integer(), keyword()) ::
          enqueue_result() | :coalesced
  def enqueue_coalesced(worker, args, seconds, opts \\ [])

  def enqueue_coalesced(worker, args, seconds, opts) when seconds in 1..31_536_000 do
    case enqueue(worker, args, Keyword.put(opts, :unique_for, seconds)) do
      {:error, :duplicate} -> :coalesced
      result -> result
    end
  end

  def enqueue_coalesced(_, _, _, _), do: {:error, :invalid_window}

  @doc "Schedule a job after a non-negative number of seconds."
  @spec enqueue_in(module(), list(), non_neg_integer()) :: enqueue_result()
  @spec enqueue_in(module(), list(), non_neg_integer(), keyword()) :: enqueue_result()
  defdelegate enqueue_in(worker, args, seconds, opts \\ []), to: Kiqside.Client

  @doc "Schedule at an absolute instant."
  @spec enqueue_at(module(), list(), DateTime.t()) :: enqueue_result()
  @spec enqueue_at(module(), list(), DateTime.t(), keyword()) :: enqueue_result()
  defdelegate enqueue_at(worker, args, at, opts \\ []), to: Kiqside.Client

  @doc "Submit 1 to 1000 argument lists in one Redis operation."
  @spec enqueue_bulk(module(), [list()]) :: bulk_result()
  @spec enqueue_bulk(module(), [list()], keyword()) :: bulk_result()
  defdelegate enqueue_bulk(worker, rows, opts \\ []), to: Kiqside.Client

  @doc "Submit a group and a {worker, args} success callback. The callback job is last."
  @spec enqueue_batch(module(), [list()], {module(), list()} | keyword()) :: bulk_result()
  @spec enqueue_batch(module(), [list()], {module(), list()} | keyword(), keyword()) ::
          bulk_result()
  defdelegate enqueue_batch(worker, rows, callback, opts \\ []), to: Kiqside.Client

  @doc "Stop new reservations across nodes. Running work continues."
  @spec pause(queue()) :: change()
  def pause(queue), do: Kiqside.Storage.backend().pause(queue)
  @doc "Allow new reservations."
  @spec resume(queue()) :: change()
  def resume(queue), do: Kiqside.Storage.backend().resume(queue)
  @doc "Get queue depths, pause flags and active, scheduled and dead counts."
  @spec stats() :: {:ok, map()} | {:error, term()}
  def stats, do: Kiqside.Storage.backend().stats()
  @doc "Reprioritize or transfer a ready job. Returns zero when no longer ready."
  @spec move(binary(), queue(), :front | :back) :: change()
  defdelegate move(id, queue, position), to: Kiqside.Move, as: :run

  @doc "Best-effort removal of queued or scheduled work. A count of one confirms removal."
  @spec cancel(binary()) :: change()
  def cancel(id), do: Kiqside.Storage.backend().cancel(id)
  @doc "Move a dead job back to its queue and reset retries."
  @spec retry_dead(binary()) :: change()
  def retry_dead(id), do: Kiqside.Storage.backend().retry_dead(id)
  @doc "Fetch a queued or scheduled job by ID."
  @spec pending(binary()) :: enqueue_result()
  def pending(id), do: Kiqside.Storage.backend().pending(id)
  @doc "Check local processor readiness and storage connectivity."
  @spec health() :: {:ok, map()} | {:error, term()}
  defdelegate health(), to: Kiqside.Health, as: :check
  @doc "Resize a dedicated queue locally until the next restart."
  @spec scale(queue(), non_neg_integer()) :: {:ok, non_neg_integer()} | {:error, term()}
  defdelegate scale(queue, target), to: Kiqside.Supervisor
  @spec result(binary()) :: {:ok, term()} | {:error, term()}
  defdelegate result(id), to: Kiqside.Result, as: :get
end
