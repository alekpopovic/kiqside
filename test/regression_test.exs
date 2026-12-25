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
end
