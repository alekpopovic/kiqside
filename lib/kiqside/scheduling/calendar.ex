defmodule Kiqside.Calendar do
  @moduledoc "Tenant runtime cron for explicitly allowed zero-argument workers. Reuse a name to edit a schedule."
  alias Kiqside.{Config, Cron, Runtime}
  alias Kiqside.Storage.Meta

  def save(name, expr, worker)
      when is_binary(name) and is_binary(expr) and is_binary(worker) and byte_size(expr) <= 128 do
    with true <- Regex.match?(~r/\A[a-z][a-z0-9_-]{0,39}\z/, name),
         {:ok, _} <- parse(name, [expr, worker]),
         {:ok, _} <-
           Meta.update("controls", %{}, fn data ->
             next = Map.put(Map.get(data, "calendar", %{}), name, [expr, worker])

             if map_size(next) <= 64,
               do: {:ok, Map.put(data, "calendar", next)},
               else: {:error, :full}
           end),
         do: {:ok, 1},
         else: (_ -> {:error, :invalid_schedule})
  end

  def save(_, _, _), do: {:error, :invalid_schedule}

  def entries do
    for {name, spec} <- Runtime.get("calendar") || %{},
        {:ok, entry} <- [parse(name, spec)],
        do: entry
  end

  defp parse(name, [expr, label]) do
    with worker when not is_nil(worker) <-
           Enum.find(Config.get(:cron_workers, []), &(inspect(&1) == label)) do
      {pattern, _, _, _, _} = Cron.parse({expr, worker, [], []})
      {:ok, {pattern, "runtime-" <> name, worker, [], []}}
    else
      _ -> :error
    end
  rescue
    _ -> :error
  end

  defp parse(_, _), do: :error
end
