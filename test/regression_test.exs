defmodule RegressionTest do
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
end
