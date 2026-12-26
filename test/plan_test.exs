defmodule PlanTest do
  use ExUnit.Case
  alias Kiqside.Flow

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "simulate routes assumed outcomes without scheduling jobs" do
    Kiqside.Tenant.bind("simulation")

    steps = [
      {"a", Work, [], []},
      {"b", Work, [], [after: ["a"]]},
      {"c", Work, [], [after: ["a"], condition: "failure"]},
      {"d", Work, [], [await: "approval"]},
      {"e", Work, [], [after: ["d"]]}
    ]

    assert {:ok,
            [
              %{status: "dead"},
              %{action: :dependency_failed},
              %{action: :run},
              %{action: :wait},
              %{status: nil}
            ]} = Flow.simulate(steps, %{"a" => "dead"})

    assert {:ok, [_, _, %{action: :skip, status: "ack"}, _, _]} = Flow.simulate(steps, %{})
    assert {:error, :invalid_outcomes} = Flow.simulate(steps, %{"missing" => "ack"})
    assert {:ok, []} = Flow.list()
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

  def steps(1, _), do: Kiqside.Template.sequence([{"a", Work, []}, {"b", Work, []}])
  def steps(2, i), do: steps(1, i) ++ Kiqside.Template.branch("b", {Work, []}, {Work, []})
  def steps(3, _), do: [{"different", Work, [], []}]

  test "template migration never rewrites scheduled steps" do
    Kiqside.Tenant.bind("template-v6")
    assert {:error, :not_found} = Kiqside.Template.migrate("absent", 1, __MODULE__, 1, 2, %{})
    assert {:ok, %{"id" => id}} = Kiqside.Template.start(__MODULE__, 1, %{}, "key")

    assert {:error, :incompatible_template} =
             Kiqside.Template.migrate(id, 1, __MODULE__, 1, 3, %{})

    assert {:ok, %{"version" => 2}} = Kiqside.Template.migrate(id, 1, __MODULE__, 1, 2, %{})
    assert {:ok, %{"steps" => [_, _, _, _]}} = Flow.get(id)

    assert {:error, :incompatible_template} =
             Kiqside.Template.migrate(id, 2, __MODULE__, 1, 2, %{})
  end
end
