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

    args = [token | Enum.map(queues, &Map.get(limits, &1, 0))]

    case Adapter.eval(@reserve, @keys ++ ["paused"] ++ Enum.map(queues, &"queue:#{&1}"), args) do
      {:ok, raw} when is_binary(raw) -> {:ok, token, raw}
      other -> other
    end
  end

  @external_resource Path.expand("../../../priv/lua/finish.lua", __DIR__)
  @finish File.read!(hd(@external_resource))
  def finish(token, :ok), do: finish(token, "ack", "", 0)
  def finish(token, {:dead, raw}), do: finish(token, "dead", raw, 0)

  def finish(token, {:schedule, job}),
    do: finish(token, "schedule", Jason.encode!(job), job.scheduled_at)

  defp finish(token, action, raw, at),
    do:
      Adapter.eval(@finish, @keys ++ ~w(dead schedule result:), [
        token,
        action,
        raw,
        at,
        Config.get(:result_ttl, 86_400),
        Config.get(:dead_limit, 10000)
      ])
end
