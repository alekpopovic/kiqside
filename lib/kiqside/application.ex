defmodule Kiqside.Application do
  @moduledoc false
  use Application
  alias Kiqside.Storage.Adapter

  @impl true
  def start(_type, _args) do
    Kiqside.Config.validate!()

    children =
      Adapter.children() ++
        [
          Kiqside.Recovery,
          Kiqside.Scheduler,
          {Kiqside.Cron, Kiqside.Config.get(:cron, [])},
          {Task.Supervisor, name: Kiqside.Tasks},
          {Kiqside.Supervisor, []}
        ]

    opts = [strategy: :rest_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
