defmodule Kiqside.Storage do
  @moduledoc """
  High-level job operations. Select a backend with :storage before startup.
  Enqueue takes a list of {job, encoded, uniqueness_key, ttl_seconds}.
  Finish and renew must reject stale tokens, returning {:ok, 0}.
  """
  @callback children() :: list()
  @callback enqueue(list()) :: tuple()
  @callback reserve(list()) :: tuple()
  @callback finish(binary(), term(), integer()) :: tuple()
  @callback renew(binary()) :: tuple()
  @callback cancel(binary()) :: tuple()
  @callback pending(binary()) :: tuple()
  @callback retry_dead(binary()) :: tuple()
  @callback pause(term()) :: tuple()
  @callback resume(term()) :: tuple()
  @callback stats() :: tuple()
  @callback promote() :: tuple()
  @callback recover() :: tuple()
  @callback results(list()) :: tuple()
  @callback value(binary()) :: tuple()
  def backend, do: Kiqside.Config.get(:storage, Kiqside.Storage.RedisBackend)
end

defmodule Kiqside.Storage.RedisBackend do
  @moduledoc false
  @behaviour Kiqside.Storage
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  defdelegate children(), to: Adapter
  def history(n), do: Kiqside.History.list(n)

  def counts do
    with {:ok, c} <- Adapter.command(["HMGET", Config.key("counts"), "ack", "dead", "schedule"]),
         do: {:ok, Enum.map(c, fn x -> String.to_integer(x || "0") end)}
  end

  defdelegate reserve(queues), to: Kiqside.Storage.Reservations
  defdelegate finish(token, outcome, us), to: Kiqside.Storage.Reservations
  defdelegate renew(token), to: Kiqside.Heartbeat
  defdelegate promote(), to: Kiqside.Scheduler, as: :redis_promote
  defdelegate recover(), to: Kiqside.Recovery, as: :redis_recover
  defdelegate cancel(id), to: Kiqside.Control
  defdelegate pending(id), to: Kiqside.Control
  defdelegate retry_dead(id), to: Kiqside.Control
  defdelegate pause(queue), to: Kiqside.Queues
  defdelegate resume(queue), to: Kiqside.Queues
  defdelegate stats(), to: Kiqside.Queues
  def results(ids), do: Adapter.command(["MGET" | Enum.map(ids, &Config.key("result:#{&1}"))])
  def value(id), do: Adapter.command(["GET", Config.key("value:" <> id)])
  @external_resource Path.expand("../../priv/lua/insert.lua", __DIR__)
  @insert Adapter.script(File.read!(hd(@external_resource)))
  @external_resource Path.expand("../../priv/lua/bulk.lua", __DIR__)
  @bulk Adapter.script(File.read!(hd(@external_resource)))
  def enqueue([{job, raw, key, ttl}]) do
    Adapter.eval(@insert, ["queue:#{job.queue}", "schedule", key], [
      raw,
      job.scheduled_at || "",
      ttl,
      Kiqside.Admission.limit()
    ])
  end

  def enqueue(rows), do: commit(rows, [])

  def commit(rows, changes) do
    keys = Enum.flat_map(rows, fn {job, _, key, _} -> ["queue:#{job.queue}", key] end)
    args = Enum.flat_map(rows, fn {_, raw, _, ttl} -> [ttl, raw] end)

    Adapter.eval(
      @bulk,
      keys,
      args ++
        [Kiqside.Admission.limit()] ++
        Enum.flat_map(changes, fn {k, old, v} -> [k, old || "", v] end)
    )
  end
end
