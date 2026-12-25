defmodule Kiqside.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Redix, {Kiqside.Config.url(), [name: :redix]}},
      {Kiqside.Supervisor, []}
    ]

    opts = [strategy: :one_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
