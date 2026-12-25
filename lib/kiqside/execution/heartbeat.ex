defmodule Kiqside.Heartbeat do
  @moduledoc false
  alias Kiqside.Storage.Adapter
  @external_resource Path.expand("../../../priv/lua/renew.lua", __DIR__)
  @renew Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def start(task, token, timeout) when timeout > 10_000 do
    owner = self()
    tenant = Kiqside.Tenant.current()

    Task.Supervisor.start_child(Kiqside.Tasks, fn ->
      Kiqside.Tenant.bind(tenant)
      Process.monitor(owner)
      Process.monitor(task.pid)
      loop(task.pid, token, 5000, 0)
    end)
  end

  def start(_, _, _), do: :ok
  def renew(token), do: Adapter.eval(@renew, ["expires"], [token])

  defp loop(pid, token, interval, failures) do
    receive do
      {:DOWN, _, _, _, _} -> :ok
    after
      interval ->
        tenant = Kiqside.Tenant.current()

        request =
          Task.Supervisor.async_nolink(Kiqside.Tasks, fn ->
            Kiqside.Tenant.bind(tenant)
            Kiqside.Storage.backend().renew(token)
          end)

        case Task.yield(request, 2000) || Task.shutdown(request, :brutal_kill) do
          {:ok, {:ok, 1}} -> loop(pid, token, 5000, 0)
          {:ok, {:ok, 0}} -> lost(pid, :expired)
          _ when failures < 2 -> loop(pid, token, 500, failures + 1)
          _ -> lost(pid, :unreachable)
        end
    end
  end

  defp lost(pid, reason) do
    Process.exit(pid, :kill)
    :telemetry.execute([:kiqside, :lease, :lost], %{count: 1}, %{reason: reason})
  end
end
