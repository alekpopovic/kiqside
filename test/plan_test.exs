defmodule PlanTest do
  use ExUnit.Case
  alias Kiqside.Flow

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "preview redacts arguments and child roots wait for the parent" do
    Kiqside.Tenant.bind("plan")
    steps = [{"a", Work, ["secret"], []}, {"b", Work, [], [after: ["a"]]}]
    assert {:ok, [%{dependencies: 0}, %{dependencies: 1}] = plan} = Flow.preview(steps)
    refute inspect(plan) =~ "secret"
    assert {:ok, []} = Flow.list()
    assert {:error, _} = Flow.preview(Enum.reverse(steps))
    assert {:ok, %{"id" => id}} = Flow.start(steps)
    assert {:ok, parent} = Flow.step_id(id, "b")
    assert {:ok, %{"id" => child}} = Flow.child(id, "b", steps, "key")
    assert {:ok, %{"id" => ^child}} = Flow.child(id, "b", steps, "key")

    assert {:ok, %{"steps" => [%{"depends_on" => [^parent]}, %{"depends_on" => [_]}]}} =
             Flow.get(child)

    assert {:error, :unknown_step} = Flow.child(id, "missing", steps, "key")
  end
end
