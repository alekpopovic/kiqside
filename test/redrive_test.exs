defmodule RedriveTest do
  use ExUnit.Case
  alias Kiqside.Redrive
  use Kiqside.Worker
  def perform(_), do: :ok

  test "quota rejection leaves the automatic replay available" do
    tenant = "quota-#{System.unique_integer([:positive])}"
    Kiqside.Tenant.bind(tenant)
    backend = Kiqside.Storage.backend()
    job = Kiqside.Job.new(__MODULE__, [])
    raw = Kiqside.Codec.encode!(job)
    assert {:ok, 1} = backend.enqueue([{job, raw, "unused", 0}])
    assert {:ok, token, _} = backend.reserve(["default"])
    assert {:ok, 1} = backend.finish(token, {:dead, raw}, 0)
    blocker = Kiqside.Job.new(__MODULE__, [])
    assert {:ok, 1} = backend.enqueue([{blocker, Kiqside.Codec.encode!(blocker), "unused", 0}])
    Application.put_env(:kiqside, :tenant_limits, %{tenant => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_limits) end)

    row = %{
      "error_category" => "worker_error",
      "worker" => Atom.to_string(__MODULE__),
      "id" => job.id,
      "failed_at" => 1
    }

    policy = %{__MODULE__ => 10}
    assert {:error, :overloaded} = Redrive.retry(row, policy)
    assert {:ok, 1} = backend.cancel(blocker.id)
    assert {:ok, 1} = Redrive.retry(row, policy)
    assert :skip = Redrive.retry(row, policy)
    assert {:ok, 1} = backend.cancel(job.id)
  end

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
