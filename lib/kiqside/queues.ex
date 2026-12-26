defmodule Kiqside.Queues do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def age(nil), do: 0

  def age(raw) do
    case Jason.decode(raw) do
      {:ok, %{"created_at" => at}} when is_integer(at) -> max(0, System.system_time(:second) - at)
      _ -> 0
    end
  end

  def pause(queue), do: change("SADD", to_string(queue))
  def resume(queue), do: change("SREM", to_string(queue))

  defp change(cmd, queue) do
    if queue in Config.queues() do
      Adapter.command([cmd, Config.key("paused"), Config.key("queue:#{queue}")])
    else
      {:error, :unknown_queue}
    end
  end

  @external_resource Path.expand("../../priv/lua/stats.lua", __DIR__)
  @stats Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def stats do
    with {:ok, rows} <- snapshot([]), do: {:ok, parse(rows)}
  end

  def metrics do
    with {:ok, [rows, counts]} <- snapshot(["metrics"]), do: {:ok, parse(rows), counts}
  end

  defp snapshot(args) do
    names = Config.queues()
    keys = ~w(active schedule dead paused) ++ Enum.map(names, &"queue:#{&1}")

    Adapter.eval(@stats, keys, args)
  end

  defp parse([active, scheduled, dead | rows]) do
    names = Config.queues()

    queues =
      Enum.zip_with(names, rows, fn name, [count, paused, age] ->
        %{name: name, head_age: age, size: count, paused: paused == 1}
      end)

    %{active: active, scheduled: scheduled, dead: dead, queues: queues}
  end
end
