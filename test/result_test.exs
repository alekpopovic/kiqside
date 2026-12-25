defmodule ResultTest do
  use ExUnit.Case

  defmodule Sum do
    use Kiqside.Worker
    def perform(values), do: {:ok, Enum.sum(values)}
  end

  defp flow do
    {:ok, index} =
      Kiqside.Workflow.enqueue([
        {:x, Sum, [3], []},
        {:y, Sum, [2], []},
        {:z, Sum, [1], [after: [:x, :y], pass_results: true]}
      ])

    index.z.id
  end

  test "join receives ordered outputs and stores its own result" do
    id = flow()

    assert Enum.any?(1..100, fn _ ->
             Process.sleep(20)
             Kiqside.result(id) == {:ok, 6}
           end)

    assert {:error, :not_found} = Kiqside.Tenant.run("east", fn -> Kiqside.result(id) end)
  end

  test "inline results are process local" do
    Kiqside.Testing.mode(:inline)
    assert {:ok, 6} = Kiqside.result(flow())
  end
end
