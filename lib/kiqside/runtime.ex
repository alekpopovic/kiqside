defmodule Kiqside.Runtime do
  @moduledoc "Shared tenant overrides refreshed every two seconds. Changes apply to subsequent reservations."
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Meta
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)
    {:ok, nil, 0}
  end

  @impl true
  def handle_info(:timeout, state) do
    with {:ok, data} <- Meta.read("controls", %{}) do
      cache(data)
      unless Config.get(:storage_only, false), do: apply_capacity(data)
    end

    {:noreply, state, 2000}
  end

  def get(k), do: :persistent_term.get({__MODULE__, Config.key("")}, %{})[k]

  @doc "Override the shared queue depth warning for this tenant."
  def set_alert_depth(depth) when depth in 1..10_000_000, do: put("alert_depth", depth)
  def set_alert_depth(_), do: {:error, :invalid_depth}

  @spec set_rate(binary(), non_neg_integer()) :: Kiqside.change()
  def set_rate(queue, n) when n in 0..1_000_000 do
    if queue in Config.queues(), do: put("rate:" <> queue, n), else: {:error, :unknown_queue}
  end

  def set_rate(_, _), do: {:error, :invalid_limit}

  @spec set_cron(binary(), boolean()) :: Kiqside.change()
  def set_cron(id, enabled) when is_boolean(enabled) do
    if Enum.any?(entries(), fn {k, _, _, _} -> k == id end),
      do: put("cron:" <> id, enabled),
      else: {:error, :unknown_cron}
  end

  @spec entries() :: [{binary(), binary(), binary(), boolean()}]
  def entries do
    static =
      for entry = {expr, w, _, _} <- Config.get(:cron, []) do
        id = elem(Kiqside.Cron.parse(entry), 1)
        {id, expr, inspect(w), get("cron:" <> id) != false}
      end

    static ++
      for {_, id, w, _, _} <- Kiqside.Calendar.entries() do
        [expr, _] = get("calendar")[String.replace_prefix(id, "runtime-", "")]
        {id, expr, inspect(w), get("cron:" <> id) != false}
      end
  end

  @spec suspend(boolean()) :: Kiqside.change()
  def suspend(value) when is_boolean(value), do: put("suspended", value)

  @doc "Create a dedicated queue shared by processors in this tenant. Maximum 64 runtime queues."
  def create_queue(name, n) when is_binary(name) and n in 1..100 do
    if Regex.match?(~r/\A[a-z][a-z0-9_-]{0,47}\z/, name) and name not in Config.queues() do
      with {:ok, data} <-
             Meta.update("controls", %{}, &insert_queue(&1, name, n)) do
        cache(data)
        {:ok, 1}
      end
    else
      {:error, :invalid_queue}
    end
  end

  def create_queue(_, _), do: {:error, :invalid_queue}

  defp insert_queue(controls, name, n) do
    queues = Map.get(controls, "queues", %{})

    if map_size(queues) < 64 and not Map.has_key?(queues, name),
      do: {:ok, Map.put(controls, "queues", Map.put(queues, name, n))},
      else: {:error, :queue_conflict}
  end

  @doc "Set processors per node for a dedicated queue. Applied on the next control refresh."
  def set_capacity(name, n) when is_binary(name) and n in 0..100 do
    if Enum.any?(Config.groups(), fn {qs, _} -> qs == [name] end),
      do: put("capacity:" <> name, n),
      else: {:error, :dedicated_queue_required}
  end

  def set_capacity(_, _), do: {:error, :invalid_capacity}

  defp apply_capacity(data) do
    queues = Map.get(data, "queues", %{})
    overrides = for {"capacity:" <> q, n} <- data, into: %{}, do: {q, n}
    targets = Map.merge(queues, overrides)
    pid = GenServer.whereis(Kiqside.Tenant.supervisor())

    if is_pid(pid) and Process.get(:applied) != {pid, targets} do
      Enum.each(targets, fn {q, n} -> Kiqside.Supervisor.scale(q, n) end)
      Process.put(:applied, {pid, targets})
    end
  catch
    :exit, _ -> :unavailable
  end

  defp put(k, v) do
    with {:ok, next} <- Meta.update("controls", %{}, fn old -> {:ok, Map.put(old, k, v)} end) do
      cache(next)
      {:ok, 1}
    end
  end

  defp cache(next) do
    key = {__MODULE__, Config.key("")}
    if :persistent_term.get(key, %{}) != next, do: :persistent_term.put(key, next)
  end
end
