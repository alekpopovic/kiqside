defmodule Kiqside.Plugins do
  @moduledoc """
  A one-for-one supervisor for host-provided OTP child specifications.
  Set `:plugins` to a list of modules or {module, options} tuples.
  Plugins run once per live worker node after queue startup. They can subscribe
  to Kiqside telemetry. Use Kiqside.Middleware for per-job callbacks.
  """
  use Supervisor

  def start_link(_),
    do: Supervisor.start_link(__MODULE__, Kiqside.Config.get(:plugins, []), name: __MODULE__)

  @impl true
  def init(children), do: Supervisor.init(children, strategy: :one_for_one)
end
