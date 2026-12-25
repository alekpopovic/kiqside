defmodule Kiqside.Admission do
  @moduledoc "Per-tenant limits on outstanding jobs, with an optional node memory watermark."
  alias Kiqside.Config

  def limit,
    do:
      Map.get(
        Config.get(:tenant_limits, %{}),
        Kiqside.Tenant.current(),
        Config.get(:max_pending, 0)
      )

  def submit(rows) do
    watermark = Config.get(:memory_limit_bytes, nil)

    if watermark && :erlang.memory(:total) >= watermark,
      do: {:error, :memory_pressure},
      else: store(rows)
  end

  defp store(rows) do
    case Kiqside.Storage.backend().enqueue(rows) do
      {:ok, -1} -> {:error, :overloaded}
      result -> result
    end
  end
end
