defmodule WorkflowTest do
  use ExUnit.Case
  alias Kiqside.Workflow

  defmodule Step do
    use Kiqside.Worker
    def perform(["fail"]), do: {:discard, :invalid}

    def perform([name]) do
      send(WorkflowTest, name)
      :ok
    end
  end

  test "validate all steps before enqueue and join prerequisites" do
    Process.register(self(), __MODULE__)
    assert {:error, _} = Workflow.enqueue([{:a, Step, [0], [after: [:a]]}])
    assert {:error, _} = Workflow.enqueue([{:a, Step, [0], []}, {:a, Step, [0], []}])

    assert {:ok, %{c: c}} =
             Workflow.enqueue([
               {:a, Step, [1], []},
               {:b, Step, [2], []},
               {:c, Step, [3], [after: [:a, :b]]}
             ])

    assert length(c.depends_on) == 2
    assert_receive 3, 3000
    assert_received 1
    assert_received 2
    refute_received 0
  end

  test "failure and completion callbacks run after all members finish" do
    Process.register(self(), __MODULE__)

    assert {:ok, _} =
             Kiqside.enqueue_batch(Step, [["fail"], ["good"]],
               failure: {Step, ["failed"]},
               complete: {Step, ["done"]}
             )

    assert_receive "done", 3000
    assert_received "good"
    assert_receive "failed", 3000
  end

  test "parked joins are released exactly once on parent cancellation" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)

    {:ok, steps} =
      Workflow.enqueue([
        {:a, Step, [], [queue: :emails]},
        {:b, Step, [], [after: [:a], queue: :emails]}
      ])

    assert {:ok, %{queues: [_, %{size: 1}]}} = Kiqside.stats()
    assert {:ok, 1} = Kiqside.cancel(steps.a.id)
    assert {:ok, %{queues: [_, %{size: 1}]}} = Kiqside.stats()
    assert {:ok, 1} = Kiqside.cancel(steps.b.id)
  end

  test "expired workflow skips execution and remains replayable" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    {:ok, index} = Workflow.enqueue([{:x, Step, [1], [queue: :emails]}], 5)
    assert {:error, :unfinished_or_expired} = Workflow.resume(index)
    Process.sleep(10)
    assert {:discard, :workflow_timeout} = Kiqside.Executor.run(index.x)
    assert %{x: {:ok, 1}} = Workflow.cancel(index)
  end

  test "retry terminal failures" do
    {:ok, index} = Workflow.enqueue([{:x, Step, ["fail"], []}])

    assert Enum.any?(1..100, fn _ ->
             Process.sleep(20)
             match?({:ok, [_]}, Workflow.resume(index))
           end)
  end

  test "only successful steps compensate in reverse order" do
    Process.register(self(), __MODULE__)

    assert {:ok, _} =
             Kiqside.Saga.enqueue([
               {Step, [1], Step, [-1]},
               {Step, [2], Step, [-2]},
               {Step, ["fail"], Step, [-3]}
             ])

    for expected <- [1, 2, -2, -1] do
      assert_receive actual, 2000
      assert actual == expected
    end

    refute_received -3
  end

  test "failed reverse step blocks earlier compensations until repaired" do
    job = Kiqside.Job.new(Step, [], condition: "compensate")

    assert {:discard, :compensation_blocked} =
             Kiqside.Executor.resolve(job, ["ack", "dead", "dead"])
  end
end
