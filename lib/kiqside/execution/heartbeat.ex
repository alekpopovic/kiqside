defmodule Kiqside.Heartbeat do
  @moduledoc false
  alias Kiqside.Storage.Adapter
  @external_resource Path.expand("../../../priv/lua/renew.lua", __DIR__)
  @renew File.read!(hd(@external_resource))
  def start(task, token, timeout) when timeout > 10_000 do
    owner = self()
    tenant = Kiqside.Tenant.current()

    Task.Supervisor.start_child(Kiqside.Tasks, fn ->
      Kiqside.Tenant.bind(tenant)
      Process.monitor(owner)
      Process.monitor(task.pid)
      loop(task.pid, token)
    end)
  end

  def start(_, _, _), do: :ok
  def renew(token), do: Adapter.eval(@renew, ["expires"], [token])

  defp loop(pid, token) do
    receive do
      {:DOWN, _, _, _, _} -> :ok
    after
      5000 ->
        case renew(token) do
          {:ok, 0} -> Process.exit(pid, :kill)
          _ -> loop(pid, token)
        end
    end
  end
end
