defmodule Kiqside.Queues do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  # Scheduled delays and retry backoff are not time spent ready for execution.
  def ready_ms(created, enqueued, scheduled) do
    max(enqueued || created * 1000, round((scheduled || 0) * 1000))
  end

  def age(nil), do: 0

  def age(raw) do
    case Jason.decode(raw) do
      {:ok, %{"created_at" => at} = job} when is_integer(at) ->
        ms = ready_ms(at, job["enqueued_ms"], job["scheduled_at"])
        max(0, div(System.system_time(:millisecond) - ms, 1000))

      _ ->
        0
    end
  end

  def replay(job) do
    %{
      job
      | retry_count: 0,
        enqueued_ms: System.system_time(:millisecond),
        failed_at: nil,
        started_at: nil,
        scheduled_at: nil,
        last_error: nil,
        error_category: nil
    }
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

  defp parse([active, scheduled, dead, pending | rows]) do
    names = Config.queues()

    queues =
      Enum.zip_with(names, rows, fn name, [count, paused, age] ->
        %{name: name, head_age: age, size: count, paused: paused == 1}
      end)

    %{
      outstanding: active + pending,
      active: active,
      scheduled: scheduled,
      dead: dead,
      queues: queues
    }
  end
end
