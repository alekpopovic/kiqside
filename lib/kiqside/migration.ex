defmodule Kiqside.Migration do
  @moduledoc "Offline, resumable conversion of pending v1 JSON to ID references. Stop consumers and producers first."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  @external_resource Path.expand("../../priv/lua/migrate.lua", __DIR__)
  @script Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def run do
    for key <- ["schedule" | Enum.map(Config.queues(), &"queue:#{&1}")], do: {key, page(key, 0)}
  end

  defp page(key, offset) do
    case Adapter.eval(@script, [key, "schedule", "jobs"], [offset]) do
      {:ok, 100} -> page(key, offset + 100)
      {:ok, n} -> {:ok, offset + n}
      error -> error
    end
  end
end
