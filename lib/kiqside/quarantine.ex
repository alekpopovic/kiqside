defmodule Kiqside.Quarantine do
  @moduledoc "Bounded incident index for unreadable deliveries. Original bytes remain in dead storage."
  alias Kiqside.Storage.Meta
  def list, do: Meta.read("quarantine", [])

  def report(raw) do
    entry = %{
      "at" => System.system_time(:second),
      "bytes" => byte_size(raw),
      "digest" => Base.encode16(:crypto.hash(:sha256, raw))
    }

    :telemetry.execute([:kiqside, :quarantine], %{count: 1}, %{tenant: Kiqside.Tenant.current()})
    Meta.update("quarantine", [], fn rows -> {:ok, Enum.take([entry | rows], 100)} end)
  end
end
