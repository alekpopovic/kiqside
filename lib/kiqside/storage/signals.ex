defmodule Kiqside.Storage.Signals do
  alias Kiqside.Storage.Adapter
  @moduledoc false
  use GenServer
  alias Kiqside.{Config, Tenant}
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Tenant.bind(id)
    {:ok, pid} = Redix.PubSub.start_link(Config.url(), socket_opts: Config.get(:socket_opts, []))
    {:ok, ref} = Redix.PubSub.subscribe(pid, Config.key("ready"))
    {:ok, ref}
  end

  @impl true
  def handle_info({:redix_pubsub, _, ref, :message, %{payload: q}}, ref) do
    if q in Config.queues(), do: Kiqside.Client.wake(q)
    {:noreply, ref}
  end

  def handle_info(_, state), do: {:noreply, state}

  def publish(q) do
    if Config.get(:redis_notifications, false),
      do: Adapter.command(["PUBLISH", Config.key("ready"), q])

    :ok
  end
end
