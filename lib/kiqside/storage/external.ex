defmodule Kiqside.Storage.External do
  @moduledoc "Use a host-managed Redix connection configured via :connection."
  @behaviour Kiqside.Storage.Adapter
  alias Kiqside.Config
  @impl true
  def children, do: []
  @impl true
  def command(cmd) do
    Redix.command(Application.fetch_env!(:kiqside, :connection), cmd,
      timeout: Config.get(:command_timeout, 5000)
    )
  catch
    :exit, reason -> {:error, {:connection_exit, reason}}
  end
end
