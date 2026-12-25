defmodule Kiqside.Queues do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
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
    names = Config.queues()
    keys = ~w(active schedule dead paused) ++ Enum.map(names, &"queue:#{&1}")

    with {:ok, [active, scheduled, dead | rows]} <- Adapter.eval(@stats, keys, []) do
      queues =
        Enum.zip_with(names, rows, fn name, [count, paused] ->
          %{name: name, size: count, paused: paused == 1}
        end)

      {:ok, %{active: active, scheduled: scheduled, dead: dead, queues: queues}}
    end
  end
end
