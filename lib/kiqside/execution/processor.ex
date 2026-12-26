defmodule Kiqside.Processor do
  @moduledoc false
  use GenServer
  require Logger
  alias Kiqside.Config
  alias Kiqside.Job
  alias Kiqside.Storage

  def start_link(queues), do: GenServer.start_link(__MODULE__, queues)
  @impl true
  def init({id, queues}) do
    Kiqside.Tenant.bind(id)
    init(queues)
  end

  def init(queues) do
    Process.flag(:trap_exit, true)
    for q <- queues, do: Registry.register(Kiqside.Wakeup, {Kiqside.Tenant.current(), q}, nil)
    send(self(), :work)
    {:ok, %{queues: queues, active: nil, idle: 25, poll: nil}}
  end

  @impl true
  def handle_info(:wake, %{active: nil, poll: ref} = state) when is_reference(ref) do
    if Process.cancel_timer(ref), do: handle_info(:work, state), else: {:noreply, state}
  end

  def handle_info(:work, %{active: nil} = state) do
    reserved = System.monotonic_time(:millisecond)

    if Kiqside.Runtime.get("suspended"), do: poll(state, 500), else: reserve(state, reserved)
  end

  def handle_info({ref, result}, %{active: %{task: %{ref: ref}} = active} = state) do
    Process.demonitor(ref, [:flush])
    complete(active, result)
    poll(state, 0)
  end

  def handle_info(
        {:DOWN, ref, :process, _, reason},
        %{active: %{task: %{ref: ref}} = active} = state
      ) do
    complete(active, {:error, reason})
    poll(state, 0)
  end

  def handle_info({:timeout, ref}, %{active: %{task: %{ref: ref}} = active} = state) do
    Task.shutdown(active.task, :brutal_kill)
    complete(active, {:error, :timeout})
    poll(state, 0)
  end

  def handle_info({:job_progress, token, percent}, %{active: %{token: token}} = state)
      when percent in 0..100 do
    Process.put(:kiqside_progress, percent)
    {:noreply, state}
  end

  def handle_info(_, state), do: {:noreply, state}

  @impl true
  def terminate(_, %{active: nil}), do: :ok

  def terminate(_, %{active: active}) do
    case Task.yield(
           active.task,
           min(Process.read_timer(active.timer) || 0, Config.get(:shutdown_timeout, 15_000))
         ) do
      {:ok, result} -> complete(active, result)
      _ -> Task.shutdown(active.task, :brutal_kill)
    end
  end

  defp start_job(state, token, raw, reserved) do
    case Job.decode(raw) do
      {:ok, job} ->
        job = %{job | started_at: System.system_time(:second)}
        Process.put(:kiqside_job, job.id)
        Process.put(:kiqside_started, System.monotonic_time(:second))
        Kiqside.Telemetry.emit(:start, job)
        start = System.monotonic_time()
        tenant = Kiqside.Tenant.current()

        owner = self()

        task =
          Task.Supervisor.async(Kiqside.Tasks, fn ->
            Process.put(:kiqside_owner, {owner, token})
            execute(tenant, token, job, reserved)
          end)

        timeout =
          if job.deadline,
            do: min(job.timeout, max(1, job.deadline - System.system_time(:millisecond))),
            else: job.timeout

        timer = Process.send_after(self(), {:timeout, task.ref}, timeout)
        Kiqside.Heartbeat.start(task, token, job.timeout, reserved)

        {:noreply,
         %{state | active: %{task: task, job: job, token: token, start: start, timer: timer}}}

      _ ->
        if Storage.backend().finish(token, {:dead, raw}, 0) == {:ok, 1},
          do: Kiqside.Quarantine.report(raw)

        poll(state, 0)
    end
  end

  defp execute(tenant, token, job, reserved) do
    Process.put(:kiqside_running, job)
    Kiqside.Tenant.bind(tenant)

    case Integer.parse(token) do
      {fence, _} -> Process.put(:kiqside_fence, fence)
      :error -> :ok
    end

    if System.monotonic_time(:millisecond) - reserved >= min(job.timeout, 10_000) + 5000 do
      {:error, :lease_expired}
    else
      Kiqside.Executor.run(job)
    end
  end

  defp poll(state, delay) do
    Process.delete(:kiqside_job)
    Process.delete(:kiqside_started)
    Process.delete(:kiqside_progress)

    timer =
      if delay == 0 do
        send(self(), :work)
        nil
      else
        Process.send_after(self(), :work, delay)
      end

    state = %{state | idle: if(delay == 0, do: 25, else: min(200, state.idle * 2))}
    {:noreply, %{state | active: nil, poll: timer}}
  end

  defp complete(active, result) do
    Process.cancel_timer(active.timer)

    result =
      if result == {:error, :timeout} and is_integer(active.job.deadline) and
           System.system_time(:millisecond) >= active.job.deadline,
         do: {:discard, :workflow_timeout},
         else: result

    outcome = Kiqside.Retry.outcome(active.job, result)

    case Kiqside.Batch.finish(
           active.token,
           outcome,
           System.convert_time_unit(System.monotonic_time() - active.start, :native, :microsecond)
         ) do
      {:ok, 1} ->
        if result == {:discard, :operator_cancelled}, do: Kiqside.Checkpoint.resume(active.job.id)
        notify(active.job, outcome, result)

        if match?({:schedule, %{retry_count: n}} when n > active.job.retry_count, outcome),
          do: Kiqside.Distributions.increment("retries", inspect(active.job.worker), 1)

        Kiqside.Flow.event(active.job.workflow_id, to_string(event(outcome)), %{
          "job" => active.job.id,
          "attempt" => active.job.retry_count
        })

        Kiqside.Telemetry.emit(event(outcome), active.job, %{
          duration: System.monotonic_time() - active.start
        })

      _ ->
        Logger.warning("Unconfirmed completion for job #{active.job.id}")
    end
  end

  defp notify(job, {:dead, _}, result), do: Kiqside.Worker.notify(job, :on_discard, result)

  defp notify(job, {:schedule, next}, result) when next.retry_count > job.retry_count,
    do: Kiqside.Worker.notify(job, :on_retry, result)

  defp notify(_, _, _), do: :ok

  defp event(:ok), do: :stop
  defp event({:value, _}), do: :stop
  defp event({:schedule, _}), do: :reschedule
  defp event({:dead, _}), do: :dead
  def order(queues, nil), do: queues
  def order([_] = queues, _), do: queues

  def order(queues, n) do
    if Config.get(:starvation_seconds, nil) && alternate?() do
      case Kiqside.Policy.oldest(queues) do
        nil -> normal_order(queues, n)
        oldest -> [oldest | List.delete(queues, oldest)]
      end
    else
      normal_order(queues, n)
    end
  end

  defp alternate? do
    promote = !Process.get(:kiqside_promote)
    Process.put(:kiqside_promote, promote)
    promote
  end

  defp normal_order(queues, n) do
    case Config.get(:queue_weights, %{}) do
      weights when map_size(weights) > 0 -> weighted(queues, weights)
      _ -> rotate(queues, n)
    end
  end

  # Smooth weighted round-robin for the first poll. Keep fallback queues available.
  defp weighted(queues, weights) do
    scores = Process.get(:kiqside_weights, %{})
    next = Map.new(queues, fn q -> {q, Map.get(scores, q, 0) + Map.get(weights, q, 1)} end)
    winner = Enum.max_by(queues, &Map.fetch!(next, &1))
    total = Enum.sum(Enum.map(queues, &Map.get(weights, &1, 1)))
    Process.put(:kiqside_weights, Map.update!(next, winner, &(&1 - total)))
    [winner | List.delete(queues, winner)]
  end

  defp rotate(queues, n) do
    i = Process.get(:kiqside_turn, 0) + 1
    Process.put(:kiqside_turn, i)

    if rem(i, n) == 0 do
      {left, right} = Enum.split(queues, rem(div(i, n), length(queues)))
      right ++ left
    else
      queues
    end
  end

  defp reserve(state, reserved) do
    case Kiqside.Batch.reserve(order(state.queues, Config.get(:fair_every, 20))) do
      {:ok, token, raw} -> start_job(state, token, raw, reserved)
      {:ok, nil} -> poll(state, state.idle)
      {:error, _} -> poll(state, 1000)
    end
  end
end
