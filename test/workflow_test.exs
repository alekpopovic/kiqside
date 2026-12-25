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
end
