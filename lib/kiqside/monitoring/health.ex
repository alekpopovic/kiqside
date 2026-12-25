defmodule Kiqside.Health do
  @moduledoc "Readiness for the local processor supervisor and Redis."
  alias Kiqside.Storage.Adapter

  def check do
    with {:ok, "PONG"} <- Adapter.command(["PING"]) do
      case Supervisor.count_children(Kiqside.Tenant.supervisor()) do
        %{active: n} when n > 0 -> {:ok, %{processors: n, redis: :up}}
        _ -> {:error, :no_processors}
      end
    end
  catch
    :exit, _ -> {:error, :unavailable}
  end
end
