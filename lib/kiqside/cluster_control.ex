defmodule Kiqside.ClusterControl do
  @moduledoc "Coordinate a maintenance drain across configured namespaces. Stop producers first and keep workers running until drain succeeds."
  alias Kiqside.{Config, Runtime, Tenant}

  def drain(timeout \\ 30_000) when is_integer(timeout) and timeout >= 0 do
    deadline = System.monotonic_time(:millisecond) + timeout

    with :ok <- each(fn -> Runtime.suspend(true) end) do
      wait(deadline, System.monotonic_time(:millisecond) + 2500)
    end
  end

  def resume, do: each(fn -> Runtime.suspend(false) end)

  defp each(fun) do
    Enum.reduce_while([nil | Config.get(:tenants, [])], :ok, fn id, _ ->
      result = if id, do: Tenant.run(id, fun), else: default(fun)

      case result do
        {:ok, _} -> {:cont, :ok}
        error -> {:halt, {:error, {id, error}}}
      end
    end)
  end

  defp default(fun) do
    old = Tenant.bind(nil)

    try do
      fun.()
    after
      Tenant.bind(old)
    end
  end

  defp wait(deadline, settled) do
    now = System.monotonic_time(:millisecond)

    cond do
      now >= deadline ->
        {:error, :drain_timeout}

      now >= settled and each(&idle/0) == :ok ->
        :ok

      true ->
        Process.sleep(100)
        wait(deadline, settled)
    end
  end

  defp idle do
    case Kiqside.stats() do
      {:ok, %{active: 0}} -> {:ok, 0}
      _ -> :busy
    end
  end
end
