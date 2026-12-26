defmodule GroupTest do
  use ExUnit.Case
  alias Kiqside.{Checkpoint, Group, Job}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "rank preserves ties and tags a batch within one tenant" do
    Kiqside.Tenant.bind("group")

    assert {:ok, [a, b, c]} =
             Group.enqueue("default", "team", [{4, Work, [1]}, {1, Work, [2]}, {1, Work, [3]}])

    assert [a.args, b.args, c.args] == [[2], [3], [1]]
    assert a.metadata["group"] == "team"
    assert {:error, :invalid_group} = Group.enqueue("default", "team", [])
    assert {:error, _} = Group.enqueue("unknown", "team", [{1, Work, []}])
    assert {:error, :invalid_group} = Group.enqueue("default", "team", [{20, Work, []}])
  end

  test "cooperative pause saves progress before releasing work" do
    Kiqside.Tenant.bind("yield")
    j = Job.new(Work, [])
    Process.put(:kiqside_running, j)
    Process.put(:kiqside_fence, 1)
    assert {:ok, _} = Checkpoint.pause(j.id)
    assert {:snooze, 5} = Checkpoint.yield_at(2)
    assert {:ok, 2} = Checkpoint.read()
    assert {:ok, _} = Checkpoint.resume(j.id)
    assert :ok = Checkpoint.yield_at(3)
  end
end
