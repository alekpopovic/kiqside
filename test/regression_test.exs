defmodule RegressionTest do
  alias Kiqside.Storage.Adapter
  use ExUnit.Case
  alias Kiqside.{Executor, Job}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: {:ok, %{count: 42}}
  end

  test "deadline wins even without prerequisite results" do
    for mode <- ~w(success failure complete compensate) do
      j = Job.new(Work, [], deadline: 1, depends_on: ["missing"], condition: mode)
      assert {:discard, :workflow_timeout} = Executor.run(j)
      assert {:discard, :workflow_timeout} = Executor.resolve(j, [nil])
    end
  end

  test "invalid timed submissions have the same error contract" do
    for steps <- [[:bad], [{:a, Work, [], [:bad]}], nil, []] do
      assert Kiqside.Workflow.enqueue(steps, 500) == Kiqside.Workflow.enqueue(steps)
    end

    assert {:error, :invalid_workflow} = Kiqside.Workflow.enqueue([], 0)
  end

  test "local outputs use the storage codec" do
    Kiqside.Testing.mode(:inline)
    assert {:ok, j} = Work.enqueue([])
    assert {:ok, %{"count" => 42}} = Kiqside.result(j.id)
  end

  test "outputs remain available past a long workflow deadline" do
    {:ok, %{a: job}} = Kiqside.Workflow.enqueue([{:a, Work, [], []}], 100_000_000)

    assert Enum.any?(1..100, fn _ ->
             Process.sleep(10)
             Kiqside.result(job.id) == {:ok, %{"count" => 42}}
           end)

    for type <- ["result", "value"] do
      assert {:ok, ttl} =
               Adapter.command(["TTL", Kiqside.Config.key(type <> ":" <> job.id)])

      assert ttl > 100_000
    end
  end
end

defmodule DependencyRetentionTest do
  use ExUnit.Case
  alias Kiqside.{Executor, Job}

  test "a delayed prerequisite can finish within the workflow retention window" do
    for mode <- ~w(success complete failure compensate) do
      job = Job.new(__MODULE__, [], condition: mode, depends_on: ["external"])
      old = %{job | created_at: job.created_at - 90_000}
      assert {:discard, :dependency_expired} = Executor.resolve(old, [nil])

      assert {:snooze, 1} =
               Executor.resolve(
                 %{old | retain_until: System.system_time(:millisecond) + 60_000},
                 [nil]
               )
    end
  end
end
