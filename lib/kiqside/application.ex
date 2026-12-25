defmodule Kiqside.Application do
  @moduledoc false
  use Application
  alias Kiqside.Storage.Adapter

  @impl true
  def start(_type, _args) do
    Kiqside.Config.validate!()

    children =
      if Kiqside.Config.get(:testing, :live) == :live do
        Adapter.children() ++
          [
            Kiqside.Recovery,
            Kiqside.Scheduler,
            {Kiqside.Cron, Kiqside.Config.get(:cron, [])},
            {Task.Supervisor, name: Kiqside.Tasks},
            {Kiqside.Supervisor, []},
            Kiqside.Nodes
          ]
      else
        []
      end

    opts = [strategy: :rest_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
