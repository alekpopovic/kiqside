defmodule Kiqside.Executor do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def run(%{depends_on: []} = job), do: perform(job)

  def run(job) do
    keys = Enum.map(job.depends_on, &Config.key("result:#{&1}"))

    case Adapter.command(["MGET" | keys]) do
      {:ok, results} -> check(job, results)
      {:error, _} -> {:snooze, 5}
    end
  end

  defp check(job, results) do
    cond do
      "cancelled" in results ->
        {:discard, :dependency_cancelled}

      "dead" in results ->
        {:discard, :dependency_failed}

      Enum.all?(results, &(&1 == "ack")) ->
        perform(job)

      System.system_time(:second) - job.created_at >= Config.get(:result_ttl, 86_400) ->
        {:discard, :dependency_expired}

      true ->
        {:snooze, 1}
    end
  end

  defp perform(job) do
    job.worker.perform(job.args)
  rescue
    error -> {:error, Exception.message(error)}
  catch
    kind, reason -> {:error, {kind, reason}}
  end
end
