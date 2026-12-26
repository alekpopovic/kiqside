defmodule EdgeCasesTest do
  use ExUnit.Case

  alias Kiqside.{
    Archiver,
    Checkpoint,
    Config,
    Executor,
    Flow,
    Idempotency,
    Job,
    Result,
    Retry,
    Testing
  }

  alias Kiqside.Storage.{Adapter, External, Listener, Meta, Redis, RedisBackend, Signals}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
    def on_retry(_, _), do: raise("hook error")
  end

  defp setting(k, v) do
    original = Application.fetch_env(:kiqside, k)
    Application.put_env(:kiqside, k, v)

    on_exit({__MODULE__, k}, fn ->
      case original do
        :error -> Application.delete_env(:kiqside, k)
        {:ok, value} -> Application.put_env(:kiqside, k, value)
      end
    end)
  end

  test "invalid and non-round-tripping payloads release distributed claims" do
    job = Job.new(Work, [])
    assert_raise RuntimeError, fn -> Idempotency.call(job, fn _ -> raise("boom") end) end
    assert {:ok, _} = Idempotency.call(job, fn _ -> {:ok, self()} end)
    assert :ok = Idempotency.call(job, fn _ -> :ok end)
    assert {:error, :invalid_result} = Result.decode("invalid", job.id)
    assert :ok = Kiqside.Worker.notify(job, :on_retry, :bad)
    assert {:error, :not_found} = Testing.with_mode(:inline, fn -> Kiqside.result("absent") end)
    assert {:error, :not_found} = Testing.perform_job(id: "absent")
    assert {:error, :invalid_saga} = Kiqside.Saga.enqueue([])
    assert {:error, :invalid_delay} = Kiqside.Client.enqueue_in(Work, [], -1)
    assert {:error, :invalid_callback} = Kiqside.enqueue_batch(Work, [[]], :bad)
    assert {:error, :invalid_callback} = Kiqside.enqueue_batch(Work, [[]], bad: :bad)
    assert {:error, _} = Kiqside.enqueue_batch(Work, [[]], success: {String, []})
    assert {:error, :invalid_request_key} = Flow.start([], "")
    assert {:error, :invalid_workflow} = Flow.start([], "fresh")
    assert {:error, :not_found} = Flow.signal("no-flow", "missing")
    assert {:error, :not_found} = Flow.pause("no-flow")
    assert {:error, :not_found} = Flow.replay("no-flow", "missing")
    assert {:error, :outside_worker} = Checkpoint.read()
    assert 0 = Kiqside.Queues.age("not json")
    assert {:error, :unknown_queue} = Kiqside.move("a", "missing", :back)
    assert {:error, :invalid_args} = Kiqside.Schema.validate(__MODULE__, [%{key: "value"}])
  end

  def __kiqside_options__, do: [args_schema: [key: :unknown]]

  test "archival retains paused and active work, and detects definition drift" do
    Kiqside.Tenant.bind("archive-edge")
    assert {:ok, %{"id" => id}} = Flow.start([{"one", Work, [], []}])
    {:ok, j} = Flow.step_id(id, "one")
    assert {:error, :not_ready} = Archiver.archive("absent")
    assert {:ok, []} = Archiver.reconcile(id)
    assert {:error, :unknown_step} = Flow.step_id(id, "incorrect")
    assert {:error, :not_ready} = Archiver.archive(id)
    assert {:ok, _} = Flow.pause(id)
    assert 0 = Archiver.sweep(0)
    assert {:ok, _} = Flow.resume(id)
    assert {:ok, t, _} = RedisBackend.reserve(["default"])
    assert {:ok, _} = Kiqside.Checkpoint.pause(j)
    assert {:ok, _} = Kiqside.Checkpoint.resume(j)
    assert {:ok, _} = Kiqside.Checkpoint.cancel(j)
    assert {:ok, 1} = Meta.update("redrive:" <> j, nil, fn _ -> {:ok, 1} end)
    assert {:ok, 1} = Meta.update("cursor:" <> j, nil, fn _ -> {:ok, 1} end)
    assert {:ok, 1} = RedisBackend.finish(t, :ok, 0)
    for key <- ~w(cursor: redrive: pause:), do: assert({:ok, nil} = Meta.fetch(key <> j))
    assert {:ok, []} = Archiver.reconcile(id)
    assert 1 = Archiver.sweep(0)
    assert :ok = Archiver.check(id)
    assert [%{"name" => "one"}] = Enum.to_list(Archiver.search(j))
    assert 1 = Archiver.prune(0)
    assert 0 = Archiver.prune(0)
    assert [] = Enum.to_list(Archiver.search(j))
    assert {:error, :archived} = Flow.signal(id, "blocked")
    assert {:error, :archived} = Flow.append(id, 1, [{"two", Work, [], []}])

    assert {:ok, _} =
             Meta.update("flow:corrupt", nil, fn _ ->
               {:ok, %{"state" => "running", "steps" => [%{"id" => j, "raw" => "invalid"}]}}
             end)

    assert {:error, [^j]} = Archiver.reconcile("corrupt")
    assert {:ok, %{"id" => other}} = Flow.start([{"lost", Work, [], []}])
    {:ok, lost} = Flow.step_id(other, "lost")
    assert {:ok, 1} = Adapter.command(["HDEL", Config.key("jobs"), "@" <> lost])
    assert {:ok, [^lost]} = Archiver.reconcile(other)
    assert 1 = Archiver.audit(0)
    assert {:error, :not_found} = Kiqside.pending(lost)
    pid = start_supervised!({Archiver, "empty-archive"})
    send(pid, :timeout)
    assert nil == :sys.get_state(pid)
  end

  test "a stale cursor cannot overwrite a newer reservation" do
    Process.put(:kiqside_running, Job.new(Work, []))
    Process.put(:kiqside_fence, 4)
    assert :ok = Checkpoint.save(22)
    Process.put(:kiqside_fence, 3)
    assert {:error, :stale} = Checkpoint.save(17)
    assert {:error, :invalid_checkpoint} = Checkpoint.save(self())
    assert {:ok, 22} = Checkpoint.read()
  end

  test "category limits respect the job budget and absolute deadline" do
    setting(:retry_policies, %{"timeout" => :discard, "worker_error" => {1, 30}})
    Config.validate!()
    job = Job.new(Work, [])
    assert {:dead, _} = Retry.outcome(job, {:error, :timeout})
    assert {:schedule, next} = Retry.outcome(job, {:error, :busy})
    assert_in_delta next.scheduled_at, System.system_time(:second) + 30, 2
    assert {:dead, _} = Retry.outcome(next, {:error, :busy})
    assert {:dead, _} = Retry.outcome(%{job | max_retries: 0}, {:error, :busy})

    assert {:dead, raw} =
             Retry.outcome(
               %{job | deadline: System.system_time(:millisecond) + 5000},
               {:snooze, 10}
             )

    assert Jason.decode!(raw)["error_category"] == "workflow_timeout"
    Application.put_env(:kiqside, :retry_policies, %{"timeout" => {2, -1}})
    assert_raise ArgumentError, fn -> Config.validate!() end
  end

  test "coalescing admits only the first equivalent job" do
    # Keep reservations out of the live pool while other tests swap its adapter.
    Kiqside.Tenant.bind("coalescing")
    payload = [System.unique_integer()]
    assert {:ok, job} = Kiqside.enqueue_coalesced(Work, payload, 20)
    assert :coalesced = Kiqside.enqueue_coalesced(Work, payload, 20)
    assert {:error, :invalid_window} = Kiqside.enqueue_coalesced(Work, payload, 0)
    assert {:ok, 1} = Kiqside.cancel(job.id)
  end

  def delay(_, _), do: :invalid

  test "retry backoff stays capped when a strategy returns an invalid delay" do
    setting(:retry_strategy, __MODULE__)
    job = %{Job.new(Work, [], max_retries: 14) | retry_count: 12}
    before = System.system_time(:second)
    assert {:schedule, next} = Retry.outcome(job, {:error, :timeout})
    assert next.scheduled_at >= before + 3600
    assert next.scheduled_at <= System.system_time(:second) + 3601
    assert next.retry_count == 13
    assert :ok = Flow.gate(nil)
    assert :ok = Kiqside.Heartbeat.start(nil, nil, 1000)
  end

  test "disconnected storage leaves archives untouched and schedules the next scan" do
    setting(:connection, MissingRedix)
    setting(:adapter, External)
    setting(:archive_after, 3600)
    assert {:error, {:connection_exit, _}} = External.command(["PING"])
    assert {:error, _} = Kiqside.pending("lost")
    assert {:error, _} = Archiver.archive("offline")
    assert {:error, _} = Kiqside.move("offline", "default", :front)
    assert Enum.all?(Kiqside.Migration.run(), fn {_, result} -> match?({:error, _}, result) end)
    setting(:batch_size, 4)
    assert {:error, _} = Kiqside.Batch.reserve(["default"])
    setting(:balance_nodes, true)
    assert MapSet.new() == Kiqside.Policy.tick([], MapSet.new())
    assert {:error, _} = Archiver.reconcile("offline")
    assert :busy = Archiver.audit(1)
    assert {:noreply, _, 5000} = Kiqside.Policy.handle_info(:timeout, MapSet.new())
    assert {:snooze, 1} = Kiqside.SharedCircuit.call(Work, {2, 100}, fn -> flunk() end)
    assert {:error, _} = Kiqside.enqueue_in(Work, [], 10)
    assert {:error, _} = Flow.start([{"test", Work, [], []}], "offline")
    assert {:noreply, nil, 60_000} = Archiver.handle_info(:timeout, nil)

    assert {:noreply, [repo: MissingRepo], 1000} =
             Listener.handle_info(:timeout, repo: MissingRepo)
  end

  test "duplicate signals are acknowledged and stored once" do
    Kiqside.Tenant.bind("duplicate-signal")
    assert {:ok, %{"id" => id}} = Flow.start([{"send", Work, [], [await: "ok"]}])
    assert :ok = Flow.signal(id, "ok")
    assert :ok = Flow.signal(id, "ok")
    assert {:ok, %{"signals" => ["ok"]}} = Flow.get(id)
    assert {:error, :duplicate} = Work.enqueue_bulk([[], []], unique_for: 20)
  end

  test "retry and deadline errors are classified" do
    j = Job.new(Work, [], max_retries: 0, depends_on: ["absent"], match_result: 1)
    assert {:discard, :missing_result} = Executor.resolve(j, ["ack"])
    assert {:dead, raw} = Retry.outcome(j, :bad)
    assert Jason.decode!(raw)["error_category"] == "invalid_return"
    assert {:dead, raw} = Retry.outcome(j, {:error, :timeout})
    assert Jason.decode!(raw)["error_category"] == "timeout"
  end

  test "external adapters pipeline in order and stop after a failed command" do
    pid = start_supervised!({Redix, Config.url()})
    setting(:connection, pid)
    setting(:adapter, External)
    setting(:archive_after, 3600)
    assert :ok = Config.validate!()
    assert {:ok, ["PONG", "hello"]} = Adapter.pipeline([["PING"], ["ECHO", "hello"]])
    assert {:error, %Redix.Error{}} = Adapter.pipeline([["GET"], ["PING"]])
    assert {:error, _} = External.command(["GET"])
  end

  test "optional settings and tenant notification children" do
    setting(:keyring, %{"v1" => :crypto.strong_rand_bytes(32)})
    setting(:active_key, "v1")
    setting(:worker_rates, %{Work => {4, 1000}})
    setting(:worker_breakers, %{Work => {3, 450}})
    setting(:tenant_limits, %{"east" => 3})
    setting(:alert_endpoints, webhook: "https://localhost:1/events")
    setting(:redis_notifications, true)
    setting(:rate_limits, default: {100, :second}, emails: {200, 1000})
    assert :ok = Config.validate!()
    assert :ok = Signals.publish("default")
    assert Enum.any?(Kiqside.Tenant.children(nil), &(&1.id == {Signals, nil}))
    assert :ok = Kiqside.Alerts.publish("default", 2)
    assert {:error, :disconnected} = Redis.command(["PING"], 999)
  end
end
