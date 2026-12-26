defmodule KiqsidePlugins.SlowWarning do
  @moduledoc "Log a warning when a heartbeat reports at least :minimum long-running jobs."
  use GenServer
  def plugin_version, do: "1.0.0"
  def compatible?(version), do: Version.match?(version, ">= 8.0.0-rc.4 and < 9.0.0-rc.0")
  require Logger

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)
    minimum = Keyword.get(opts, :minimum, 1)
    true = is_integer(minimum) and minimum > 0
    :telemetry.detach(__MODULE__)
    :ok = :telemetry.attach(__MODULE__, [:kiqside, :jobs, :slow], &__MODULE__.warn/4, minimum)
    {:ok, nil}
  end

  def warn(_, %{count: count}, _, minimum) when count >= minimum do
    Logger.warning("Kiqside worker reports #{count} long-running jobs")
  end

  def warn(_, _, _, _), do: :ok

  @impl true
  def terminate(_, _), do: :telemetry.detach(__MODULE__)
end
