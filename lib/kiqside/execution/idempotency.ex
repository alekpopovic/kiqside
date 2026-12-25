defmodule Kiqside.Idempotency do
  @moduledoc "Redis middleware caching successful returns before ACK. Use business-level idempotency for concurrent attempts and crashes during side effects."
  @behaviour Kiqside.Middleware
  alias Kiqside.{Config, Storage.Adapter}
  @impl true
  def call(job, next) do
    key = Config.key("done:" <> job.id)

    case Adapter.command(["GET", key]) do
      {:ok, "ok"} ->
        :ok

      {:ok, nil} ->
        result = next.(job)

        if result == :ok,
          do: Adapter.command(["SET", key, "ok", "EX", Config.get(:result_ttl, 86_400)])

        result

      {:error, _} ->
        {:snooze, 1}
    end
  end
end
