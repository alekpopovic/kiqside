defmodule Kiqside.Storage.Reservations do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  @keys ~w(active expires)
  @external_resource Path.expand("../../../priv/lua/reserve.lua", __DIR__)
  @reserve File.read!(hd(@external_resource))
  def reserve(queues) do
    token = Base.url_encode64(:crypto.strong_rand_bytes(18))

    limits =
      Map.new(Config.get(:rate_limits, []), fn {queue, count} ->
        {to_string(queue), Config.count!(count)}
      end)

    args = [
      token
      | Enum.flat_map(queues, fn q ->
          [Map.get(limits, q, 0), Config.queue_option(q, :global_limit, 0)]
        end)
    ]

    case Adapter.eval(@reserve, @keys ++ ["paused"] ++ Enum.map(queues, &"queue:#{&1}"), args) do
      {:ok, raw} when is_binary(raw) -> {:ok, token, raw}
      other -> other
    end
  end

  @external_resource Path.expand("../../../priv/lua/finish.lua", __DIR__)
  @finish File.read!(hd(@external_resource))
  def finish(token, result), do: finish(token, result, 0)
  def finish(token, :ok, us), do: finish(token, "ack", "", 0, us)
  def finish(token, {:dead, raw}, us), do: finish(token, "dead", raw, 0, us)

  def finish(token, {:schedule, job}, us),
    do: finish(token, "schedule", Jason.encode!(job), job.scheduled_at, us)

  defp finish(token, action, raw, at, us),
    do:
      Adapter.eval(@finish, @keys ++ ~w(dead schedule result:), [
        token,
        action,
        raw,
        at,
        Config.get(:result_ttl, 86_400),
        Config.get(:dead_limit, 10000),
        us,
        Config.get(:history_limit, 1000)
      ])
end
