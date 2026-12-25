defmodule LifecycleTest do
  use ExUnit.Case
  alias Kiqside.{Executor, Job}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "cancelled prerequisites terminate dependants immediately" do
    {:ok, parent} = Work.enqueue_in([], 100)
    assert {:ok, 1} = Kiqside.cancel(parent.id)

    assert {:discard, :dependency_cancelled} =
             Executor.run(Job.new(Work, [], depends_on: [parent.id]))
  end
end
