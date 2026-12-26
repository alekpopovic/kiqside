defmodule Kiqside.Redrive do
  @moduledoc """
  Opt-in single automatic replay per job ID for explicitly idempotent workers.
  Only standalone worker errors are eligible. A durable receipt is claimed
  before retrying. An uncertain replay requires an operator to reconcile it.
  """
  use GenServer
  alias Kiqside.{Config, Inventory, Tenant}
  alias Kiqside.Storage.Meta
  def start_link(id), do: GenServer.start_link(__MODULE__, id)

  def init(id) do
    Tenant.bind(id)
    {:ok, nil, 30_000}
  end

  def handle_info(:timeout, state) do
    case Inventory.dead_page(state) do
      {:ok, jobs, next} ->
        policy = Config.get(:redrive, %{})
        Enum.each(jobs, &retry(&1, policy))

        if next do
          {:noreply, next, 250}
        else
          {:noreply, nil, 30_000}
        end

      _ ->
        {:noreply, state, 30_000}
    end
  end

  def retry(
        %{"error_category" => "worker_error", "id" => id, "failed_at" => at} = j,
        rules
      )
      when is_integer(at) and is_binary(id) do
    with name when is_binary(name) <- j["worker"],
         nil <- j["workflow_id"],
         {_, delay} when is_integer(delay) and delay > 0 <-
           Enum.find(rules, fn {w, _} -> Atom.to_string(w) == name end),
         true <- System.system_time(:second) - at >= delay,
         {:ok, _} <-
           Meta.update("redrive:" <> id, nil, fn
             nil -> {:ok, at}
             _ -> {:error, :claimed}
           end) do
      result = Kiqside.retry_dead(id)
      # Admission failed atomically. Keep the receipt for all uncertain outcomes.
      if result == {:error, :overloaded}, do: Meta.delete("redrive:" <> id)
      Kiqside.Insights.audit("redrive", id, elem(result, 0), "system")
      result
    else
      _ -> :skip
    end
  end

  def retry(_, _), do: :skip
end
