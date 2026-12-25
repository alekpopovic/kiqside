defmodule Kiqside.Admission do
  @moduledoc "Per-tenant limits on outstanding jobs, with an optional node memory watermark."
  alias Kiqside.Config

  def concurrency, do: Map.get(Config.get(:tenant_concurrency, %{}), Kiqside.Tenant.current(), 0)

  def limit,
    do:
      Map.get(
        Config.get(:tenant_limits, %{}),
        Kiqside.Tenant.current(),
        Config.get(:max_pending, 0)
      )

  def submit(rows, changes \\ []) do
    watermark = Config.get(:memory_limit_bytes, nil)

    if watermark && :erlang.memory(:total) >= watermark,
      do: {:error, :memory_pressure},
      else: store(rows, changes)
  end

  defp store(rows, changes) do
    backend = Kiqside.Storage.backend()
    result = if changes == [], do: backend.enqueue(rows), else: backend.commit(rows, changes)

    case result do
      {:ok, -2} -> {:error, :conflict}
      {:ok, -1} -> {:error, :overloaded}
      result -> result
    end
  end
end
