if Code.ensure_loaded?(Ecto.Adapters.SQL) and Code.ensure_loaded?(Postgrex.Notifications) do
  defmodule Kiqside.Storage.Listener do
    alias Kiqside.Storage.Schema
    @moduledoc false
    use GenServer
    alias Kiqside.{Config, Tenant}
    def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
    @impl true
    def init(opts), do: {:ok, opts, 0}
    @impl true
    def handle_info(:timeout, opts) do
      repo = Keyword.fetch!(opts, :repo)

      if Process.whereis(repo) do
        connect(repo)
      else
        {:noreply, opts, 1000}
      end
    end

    def handle_info({:notification, _, _, "kiqside_ready", digest}, state) do
      for id <- [nil | Config.get(:tenants, [])] do
        Tenant.bind(id)

        if Base.encode16(:erlang.md5(Config.key("")), case: :lower) == digest,
          do: Enum.each(Config.queues(), &Kiqside.Client.wake/1)
      end

      {:noreply, state}
    end

    defp connect(repo) do
      if Config.get(:auto_migrate, false), do: Schema.migrate(repo)

      options =
        repo.config()
        |> Keyword.take([
          :hostname,
          :port,
          :username,
          :password,
          :database,
          :ssl,
          :socket_dir,
          :socket,
          :parameters,
          :socket_options
        ])
        |> Keyword.merge(auto_reconnect: true, sync_connect: false)

      {:ok, pid} = Postgrex.Notifications.start_link(options)
      Postgrex.Notifications.listen(pid, "kiqside_ready")
      {:noreply, pid}
    rescue
      _ -> {:noreply, [repo: repo], 2000}
    end
  end
end
