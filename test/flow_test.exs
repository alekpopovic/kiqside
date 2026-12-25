defmodule FlowTest do
  use ExUnit.Case
  alias Kiqside.Flow

  defmodule Work do
    use Kiqside.Worker
    def perform(values), do: {:ok, Enum.sum(values)}
  end

  defp done(id) do
    Enum.any?(1..200, fn _ ->
      Process.sleep(15)
      {:ok, f} = Flow.status(id)
      Enum.all?(f["steps"], &(&1["status"] == "ack"))
    end)
  end

  test "persistent definition and status without arguments" do
    assert {:ok, %{"id" => id, "version" => 1}} = Flow.start([{"sum", Work, [2], []}])
    assert done(id)
    assert {:ok, %{"steps" => [%{"raw" => _}]}} = Flow.get(id)
    assert {:ok, %{"steps" => [step]}} = Flow.status(id)
    refute Map.has_key?(step, "raw")
    assert {:error, :not_found} = Kiqside.Tenant.run("west", fn -> Flow.get(id) end)
  end
end
