# Two independent BEAM instances. Use only the isolated harness in handoff.sh.
alias Kiqside.Storage.{Adapter, Reservations}

defmodule HandoffWorker do
  use Kiqside.Worker
  def perform([]), do: :ok
end

Application.put_env(:kiqside, :storage_only, true)
Application.put_env(:kiqside, :namespace, "ks-handoff")
Application.put_env(:kiqside, :tenants, [])
{:ok, _} = Application.ensure_all_started(:kiqside)
effect = Kiqside.Config.key("effect")
lease = Kiqside.Config.key("prior")

case System.argv() do
  ["claim"] ->
    {:ok, _} = HandoffWorker.enqueue([], timeout: 1000)
    {:ok, token, raw} = Reservations.reserve(["default"])
    {:ok, "OK"} = Adapter.command(["SET", lease, token])
    {:ok, "OK"} = Adapter.command(["SET", effect, raw, "NX"])
    # Lose the entire VM between recording an idempotent effect and acknowledgement.
    System.halt(0)

  ["recover"] ->
    true =
      Enum.any?(1..45, fn _ ->
        Process.sleep(250)
        Kiqside.Recovery.recover() == {:ok, 1}
      end)

    {:ok, old} = Adapter.command(["GET", lease])
    {:ok, next, raw} = Reservations.reserve(["default"])
    true = next != old
    {:ok, 0} = Reservations.finish(old, :ok)
    {:ok, ^raw} = Adapter.command(["GET", effect])
    {:ok, nil} = Adapter.command(["SET", effect, raw, "NX"])
    {:ok, 1} = Reservations.finish(next, :ok)
    {:ok, %{active: 0, scheduled: 0, dead: 0, queues: queues}} = Kiqside.stats()
    true = Enum.all?(queues, &(&1.size == 0))
    IO.puts("Recovered the lease, rejected the old token and preserved the single effect")
end
