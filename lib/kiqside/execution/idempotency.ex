defmodule Kiqside.Idempotency do
  @moduledoc """
  Redis middleware for replay suppression. A crashed owner's claim expires after the worker timeout plus five seconds.
  Keep business-level idempotency for the gap between an external side effect and the Redis commit.
  """
  @behaviour Kiqside.Middleware
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  @claim Adapter.script("""
         local v=redis.call('GET',KEYS[1])
         if v then return v end
         redis.call('SET',KEYS[1],ARGV[1],'PX',ARGV[2])
         return 'acquired'
         """)
  @commit Adapter.script("""
          if redis.call('GET',KEYS[1])~=ARGV[1] then return 0 end
          if ARGV[2]=='' then return redis.call('DEL',KEYS[1]) end
          redis.call('SET',KEYS[1],ARGV[2],'EX',ARGV[3])
          return 1
          """)
  @impl true
  def call(job, next) do
    key = "done:" <> job.id
    token = "lock:" <> Base.url_encode64(:crypto.strong_rand_bytes(16))

    case Adapter.eval(@claim, [key], [token, job.timeout + 5000]) do
      {:ok, "ok"} -> :ok
      {:ok, "acquired"} -> execute(job, next, key, token)
      {:ok, "value:" <> raw} -> Kiqside.Result.decode(raw, job.id)
      _ -> {:snooze, 1}
    end
  end

  defp execute(job, next, key, token) do
    result = next.(job)

    payload =
      case result do
        :ok ->
          "ok"

        {:ok, v} ->
          case Kiqside.Result.encode(job, v) do
            {:value, raw} -> "value:" <> raw
            _ -> ""
          end

        _ ->
          ""
      end

    Adapter.eval(@commit, [key], [token, payload, Config.get(:result_ttl, 86_400)])
    result
  catch
    kind, reason ->
      Adapter.eval(@commit, [key], [token, "", 1])
      :erlang.raise(kind, reason, __STACKTRACE__)
  end
end
