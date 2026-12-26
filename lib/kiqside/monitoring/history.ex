defmodule Kiqside.History do
  @moduledoc "Recent outcomes without arguments, error text or metadata."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def list(n \\ 100) when n in 1..1000 do
    case Kiqside.Storage.backend() do
      Kiqside.Storage.RedisBackend -> redis(n)
      module -> module.history(n)
    end
  end

  def event(raw, outcome, us) do
    data = Jason.decode!(raw)

    status =
      case outcome do
        {:schedule, _} -> "schedule"
        {:dead, _} -> "dead"
        _ -> "ack"
      end

    data
    |> Map.take(~w(id worker queue depends_on workflow_id workflow_step))
    |> Map.merge(%{
      "category" => category(outcome),
      "status" => status,
      "attempt" => data["retry_count"],
      "at" => Integer.to_string(System.system_time(:second)),
      "duration_us" => us
    })
  end

  defp category({:dead, raw}), do: Jason.decode!(raw)["error_category"]
  defp category(_), do: nil

  defp redis(n) do
    with {:ok, rows} <- Adapter.command(["LRANGE", Config.key("history"), 0, n - 1]),
         do: {:ok, Enum.map(rows, &Jason.decode!/1)}
  end
end
