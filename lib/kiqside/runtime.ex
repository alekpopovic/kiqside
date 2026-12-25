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
    with {:ok, data} <- Meta.read("controls", %{}), do: cache(data)
    {:noreply, state, 2000}
  end

  def get(k), do: :persistent_term.get({__MODULE__, Config.key("")}, %{})[k]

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
    for entry = {expr, w, _, _} <- Config.get(:cron, []) do
      id = elem(Kiqside.Cron.parse(entry), 1)
      {id, expr, inspect(w), get("cron:" <> id) != false}
    end
  end

  @spec suspend(boolean()) :: Kiqside.change()
  def suspend(value) when is_boolean(value), do: put("suspended", value)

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
