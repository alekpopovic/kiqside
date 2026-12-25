defmodule Kiqside.Application do
  @moduledoc false
  use Application
  alias Kiqside.Storage.Adapter

  @impl true
  def start(_type, _args) do
    Kiqside.Config.validate!()

    children =
      if Kiqside.Config.get(:testing, :live) == :live do
        tenants = Kiqside.Config.get(:tenants, [])

        Adapter.children() ++
          [
            {Registry, keys: :unique, name: Kiqside.Tenants},
            {Task.Supervisor, name: Kiqside.Tasks}
          ] ++ Enum.flat_map([nil | tenants], &Kiqside.Tenant.children/1)
      else
        []
      end

    opts = [strategy: :rest_for_one, name: Kiqside.ApplicationSupervisor]
    Supervisor.start_link(children, opts)
  end
end
