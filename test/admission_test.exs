defmodule AdmissionTest do
  use ExUnit.Case

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "tenant backlog limits reject the entire batch" do
    Application.put_env(:kiqside, :tenant_limits, %{"east" => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_limits) end)

    Kiqside.Tenant.run("east", fn ->
      assert {:error, :overloaded} = Work.enqueue_bulk([[1], [2]])
      {:ok, j} = Work.enqueue_in([], 60)
      assert {:error, :overloaded} = Work.enqueue([])
      assert {:ok, 1} = Kiqside.cancel(j.id)
    end)
  end
end
