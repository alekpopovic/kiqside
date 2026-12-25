defmodule Kiqside.Nodes do
  @moduledoc "Node heartbeats expire after fifteen seconds."
  use GenServer
  alias Kiqside.Storage.{Adapter, Meta}
  @external_resource Path.expand("../../../priv/lua/nodes.lua", __DIR__)
  @script Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)
    {:ok, Base.url_encode64(:crypto.strong_rand_bytes(12)), 0}
  end

  @impl true
  def handle_info(:timeout, id) do
    publish(id)
    {:noreply, id, 5000}
  end

  def publish(id) do
    children = Supervisor.which_children(Kiqside.Tenant.supervisor())
    {:ok, host} = :inet.gethostname()
    active = for {_, pid, _, _} <- children, is_pid(pid), j = job_id(pid), do: j

    data = %{
      id: id,
      node: node(),
      hostname: to_string(host),
      processors: length(children),
      active: active,
      memory: :erlang.memory(:total),
      version: to_string(Application.spec(:kiqside, :vsn)),
      at: System.system_time(:second)
    }

    if Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend do
      query(id, Jason.encode!(data))
    else
      Meta.update("nodes", [], fn rows ->
        keep = Enum.reject(current(rows), &(&1["id"] == id))
        {:ok, [Jason.decode!(Jason.encode!(data)) | keep]}
      end)
    end
  end

  defp job_id(pid) do
    case Process.info(pid, :dictionary) do
      {:dictionary, dict} -> Keyword.get(dict, :kiqside_job)
      _ -> nil
    end
  end

  defp current(rows), do: Enum.filter(rows, &(&1["at"] > System.system_time(:second) - 15))

  defp portable do
    with {:ok, rows} <- Meta.read("nodes", []), do: {:ok, current(rows)}
  end

  def list,
    do:
      if(Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend,
        do: query("", ""),
        else: portable()
      )

  defp query(id, json) do
    with {:ok, rows} <- Adapter.eval(@script, ~w(nodes node_data), [id, json]),
         do: {:ok, Enum.map(rows, &Jason.decode!/1)}
  end
end
