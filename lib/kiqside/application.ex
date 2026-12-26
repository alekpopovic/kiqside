defmodule Kiqside.Application do
  @moduledoc false
  use Application
  alias Kiqside.Storage

  @impl true
  def start(_type, _args) do
    Kiqside.Config.validate!()

    children =
      cond do
        Kiqside.Config.get(:testing, :live) != :live ->
          []

        Kiqside.Config.get(:storage_only, false) ->
          Storage.backend().children()

        true ->
          tenants = Kiqside.Config.get(:tenants, [])

          Storage.backend().children() ++
            [
              {Registry, keys: :unique, name: Kiqside.Tenants},
              {Registry, keys: :duplicate, name: Kiqside.Wakeup},
              Kiqside.Distributions,
              Kiqside.Batch,
              Kiqside.Circuit,
              Supervisor.child_spec({Task.Supervisor, name: Kiqside.Webhooks, max_children: 16},
                id: Kiqside.Webhooks
              ),
              {Task.Supervisor, name: Kiqside.Tasks}
            ] ++ Enum.flat_map([nil | tenants], &Kiqside.Tenant.children/1) ++ [Kiqside.Plugins]
      end

    opts = [strategy: :rest_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
