defmodule Kiqside.Control do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Job
  alias Kiqside.Storage.Adapter

  @external_resource Path.expand("../../priv/lua/cancel.lua", __DIR__)
  @body File.read!(hd(@external_resource))
  @external_resource Path.expand("../../priv/lua/dependents.lua", __DIR__)
  @cancel Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)) <> @body)
  def cancel(id) when is_binary(id) do
    case Adapter.eval(@cancel, ["jobs", "schedule", "result:#{id}"], [
           "@" <> id,
           Config.get(:result_ttl, 86_400)
         ]) do
      {:ok, 0} -> {:error, :not_found}
      result -> result
    end
  end

  def pending(id) when is_binary(id) do
    case Adapter.command(["HGET", Config.key("jobs"), "@" <> id]) do
      {:ok, nil} -> {:error, :not_found}
      {:ok, raw} -> Job.decode(raw)
      error -> error
    end
  end

  @external_resource Path.expand("../../priv/lua/replay.lua", __DIR__)
  @replay Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def retry_dead(id) when is_binary(id) do
    with {:ok, raw} <- indexed(id),
         {:ok, job} <- Job.decode(raw) do
      updated = Kiqside.Queues.replay(job)

      case Adapter.eval(@replay, ["dead", "queue:#{job.queue}", "result:#{id}"], [
             raw,
             Kiqside.Codec.encode!(updated),
             Kiqside.Admission.limit()
           ]) do
        {:ok, -1} -> {:error, :overloaded}
        other -> other
      end
    end
  end

  defp indexed(id) do
    case Adapter.command(["HGET", Config.key("dead-index"), id]) do
      {:ok, nil} -> find("dead", id, 0)
      other -> other
    end
  end

  defp find(key, id, offset) do
    with {:ok, rows} <- Adapter.command(["LRANGE", Config.key(key), offset, offset + 99]) do
      case Enum.find(rows, &match?({:ok, %{"id" => ^id}}, Jason.decode(&1))) do
        nil when length(rows) == 100 -> find(key, id, offset + 100)
        nil -> {:error, :not_found}
        raw -> {:ok, raw}
      end
    end
  end
end
