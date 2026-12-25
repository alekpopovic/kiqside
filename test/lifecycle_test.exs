defmodule LifecycleTest do
  use ExUnit.Case
  alias Kiqside.{Executor, Job}
  alias Kiqside.Storage.Adapter

  defmodule Work do
    use Kiqside.Worker
    def perform(["wrapped"]), do: :ok
    def perform(_), do: :unwrapped
  end

  test "cancelled prerequisites terminate dependants immediately" do
    {:ok, parent} = Work.enqueue_in([], 100)
    assert {:ok, 1} = Kiqside.cancel(parent.id)

    assert {:discard, :dependency_cancelled} =
             Executor.run(Job.new(Work, [], depends_on: [parent.id]))
  end

  test "manual replay clears stale failure status" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    job = Job.new(Work, [], queue: :emails)
    raw = Jason.encode!(job)
    Adapter.command(["LPUSH", Kiqside.Config.key("dead"), raw])
    Adapter.command(["SET", Kiqside.Config.key("result:#{job.id}"), "dead"])
    assert {:ok, 1} = Kiqside.retry_dead(job.id)
    assert {:snooze, 1} = Executor.run(Job.new(Work, [], depends_on: [job.id]))
    Kiqside.cancel(job.id)
  end

  defmodule Wrapper do
    @behaviour Kiqside.Middleware
    def call(job, next), do: next.(%{job | args: ["wrapped"]})
  end

  test "middleware wraps execution" do
    Application.put_env(:kiqside, :middleware, [Wrapper])
    on_exit(fn -> Application.delete_env(:kiqside, :middleware) end)
    assert :ok = Executor.run(Job.new(Work, []))
  end

  def delay(_, _), do: 77

  test "custom retry strategy" do
    Application.put_env(:kiqside, :retry_strategy, __MODULE__)
    on_exit(fn -> Application.delete_env(:kiqside, :retry_strategy) end)
    {:schedule, j} = Kiqside.Retry.outcome(Job.new(Work, []), {:error, :busy})
    assert_in_delta j.scheduled_at, System.system_time(:second) + 77, 2
  end

  test "migrate legacy pending work twice and cancel by ID" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    j = Job.new(Work, [], queue: :emails)

    Adapter.command([
      "LPUSH",
      Kiqside.Config.key("queue:emails"),
      Jason.encode!(j)
    ])

    for _ <- 1..2, do: Kiqside.Migration.run()
    assert {:ok, ^j} = Kiqside.pending(j.id)
    assert {:ok, 1} = Kiqside.cancel(j.id)
    assert {:error, :not_found} = Kiqside.pending(j.id)
  end

  test "scheduled legacy payloads survive a multi-page migration" do
    alias Kiqside.Storage.Adapter
    key = Kiqside.Config.key("schedule")
    jobs = for _ <- 1..102, do: Job.new(Work, [])
    args = Enum.flat_map(jobs, fn j -> [System.system_time(:second) + 3600, Jason.encode!(j)] end)
    Adapter.command(["ZADD", key | args])
    Kiqside.Migration.run()
    for j <- jobs, do: assert({:ok, 1} == Kiqside.cancel(j.id))
  end
end
