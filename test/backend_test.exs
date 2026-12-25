defmodule BackendTest do
  use ExUnit.Case
  alias Kiqside.Storage.ETS

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "ETS storage lifecycle" do
    start_supervised!(ETS)
    lifecycle(ETS)
  end

  defp lifecycle(b) do
    j = Kiqside.Job.new(Work, [])
    raw = Kiqside.Codec.encode!(j)
    row = {j, raw, "key", 1}
    assert {:ok, 1} = b.enqueue([row])
    assert {:ok, 0} = b.enqueue([row])
    assert {:ok, ^j} = b.pending(j.id)
    assert {:ok, 1} = b.pause(:default)
    assert {:ok, nil} = b.reserve(["default"])
    assert {:ok, 1} = b.resume(:default)
    assert {:ok, t, ^raw} = b.reserve(["default"])
    assert {:ok, 1} = b.renew(t)
    assert {:ok, 1} = b.finish(t, {:dead, raw}, 0)
    assert {:ok, 0} = b.finish(t, :ok, 0)
    assert {:ok, 1} = b.retry_dead(j.id)
    assert {:ok, t, _} = b.reserve(["default"])
    assert {:ok, 1} = b.finish(t, {:schedule, %{j | scheduled_at: 1}}, 0)
    assert {:ok, 1} = b.promote()
    assert {:ok, 1} = b.cancel(j.id)
    assert {:ok, ["cancelled"]} = b.results([j.id])
    assert {:ok, [nil]} = Kiqside.Tenant.run("east", fn -> b.results([j.id]) end)
    assert {:ok, 0} = b.recover()
    assert {:ok, %{active: 0, dead: 0}} = b.stats()
  end
end
