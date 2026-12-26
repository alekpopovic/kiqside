defmodule RedriveTest do
  use ExUnit.Case
  alias Kiqside.Redrive

  test "only one replay is attempted even after an uncertain result" do
    Kiqside.Tenant.bind("redrive")

    row = %{
      "error_category" => "worker_error",
      "worker" => Atom.to_string(__MODULE__),
      "id" => "unknown",
      "failed_at" => 1
    }

    policy = %{__MODULE__ => 10}
    assert :skip = Redrive.retry(%{}, policy)
    assert {:ok, nil, 30_000} = Redrive.init("redrive")
    assert {:noreply, nil, 30_000} = Redrive.handle_info(:timeout, nil)
    assert :skip = Redrive.retry(row, %{})
    assert :skip = Redrive.retry(Map.put(row, "workflow_id", "parent"), policy)
    assert {:error, :not_found} = Redrive.retry(row, policy)
    assert :skip = Redrive.retry(row, policy)
  end
end
