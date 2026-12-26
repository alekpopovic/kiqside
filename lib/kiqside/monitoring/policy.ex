defmodule Kiqside.Policy do
  @moduledoc "Optional per-tenant queue alerts and bounded local scaling. Configure :alert_depth and :adaptive as queue => {min,max}."
  use GenServer
  alias Kiqside.Config
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)
    {:ok, _} = Registry.register(Kiqside.Tenants, {__MODULE__, id}, nil)
    {:ok, MapSet.new(), 5000}
  end

  @impl true
  def handle_info(:timeout, seen) do
    next =
      case Kiqside.stats() do
        {:ok, s} -> tick(s.queues, seen)
        _ -> seen
      end

    {:noreply, next, 5000}
  end

  def tick(queues, seen) do
    if seconds = Config.get(:starvation_seconds, nil) do
      waiting =
        for q <- queues,
            q.size > 0,
            !q.paused,
            Map.get(q, :head_age, 0) >= seconds,
            do: {q.name, q.head_age}

      Registry.update_value(Kiqside.Tenants, key(), fn _ ->
        {System.monotonic_time(:second), Enum.sort_by(waiting, &elem(&1, 1), :desc)}
      end)
    end

    nodes = if Config.get(:balance_nodes, false), do: node_count(), else: 1

    depth = Kiqside.Runtime.get("alert_depth") || Config.get(:alert_depth, :infinity)

    Enum.reduce(queues, MapSet.new(), fn q, acc ->
      adapt(%{q | size: ceil(q.size / nodes)}, Config.get(:adaptive, %{})[q.name])

      if q.size >= depth do
        alert(seen, q)
        MapSet.put(acc, q.name)
      else
        acc
      end
    end)
  end

  defp key, do: {__MODULE__, Kiqside.Tenant.current()}

  @doc false
  def oldest(queues) do
    cutoff = System.monotonic_time(:second) - 10

    case Registry.lookup(Kiqside.Tenants, key()) do
      [{_, {at, waiting}}] when at >= cutoff ->
        List.first(for {q, _} <- waiting, q in queues, do: q)

      _ ->
        nil
    end
  end

  defp node_count do
    case Kiqside.Nodes.list() do
      {:ok, rows} -> max(1, length(rows))
      _ -> 1
    end
  end

  defp alert(seen, q) do
    unless MapSet.member?(seen, q.name) do
      Kiqside.Alerts.publish(q.name, q.size)

      :telemetry.execute([:kiqside, :alert], %{depth: q.size}, %{
        queue: q.name,
        tenant: Kiqside.Tenant.current()
      })
    end
  end

  defp adapt(%{paused: false, name: name, size: n} = q, {low, high}) do
    children = Supervisor.which_children(Kiqside.Tenant.supervisor())
    current = Enum.count(children, &match?({{[^name], _}, _, _, _}, &1))

    next =
      cond do
        Map.get(q, :head_age, 0) >= Config.get(:scale_wait_seconds, :infinity) -> current + 1
        n > current -> current + 1
        n == 0 -> current - 1
        true -> current
      end
      |> max(low)
      |> min(high)

    if next != current and is_nil(Kiqside.Runtime.get("capacity:" <> name)),
      do: Kiqside.scale(name, next)
  end

  defp adapt(_, _), do: :ok
end
