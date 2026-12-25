defmodule Kiqside.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children =
      Kiqside.Storage.Redis.children() ++
        [
          Kiqside.Recovery,
          Kiqside.Scheduler,
          {Task.Supervisor, name: Kiqside.Tasks},
          {Kiqside.Supervisor, []}
        ]

    opts = [strategy: :rest_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
