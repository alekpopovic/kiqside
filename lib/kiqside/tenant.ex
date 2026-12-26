defmodule Kiqside.Tenant do
  @moduledoc "Process-scoped tenant selection. Resolve and authorize tenants in your application before calling run/2."
  alias Kiqside.Config
  def current, do: Process.get(__MODULE__)
  @doc false
  def bind(id), do: Process.put(__MODULE__, id)

  def run(id, fun) when is_binary(id) and is_function(fun, 0) do
    if id in Config.get(:tenants, []) do
      previous = bind(id)

      try do
        fun.()
      after
        bind(previous)
      end
    else
      {:error, :unknown_tenant}
    end
  end

  def prefix do
    case current() do
      nil -> ""
      id -> "tenant:" <> Base.url_encode64(id, padding: false) <> ":"
    end
  end

  def supervisor(id \\ current())
  def supervisor(nil), do: Kiqside.Supervisor
  def supervisor(id), do: {:via, Registry, {Kiqside.Tenants, id}}

  def children(id) do
    policies =
      if Config.get(:alert_depth, nil) || Config.get(:adaptive, nil) ||
           Config.get(:starvation_seconds, nil),
         do: [{Kiqside.Policy, id}],
         else: []

    policies =
      if Config.get(:redis_notifications, false),
        do: [{Kiqside.Storage.Signals, id} | policies],
        else: policies

    policies =
      if Enum.any?([:archive_after, :archive_retention, :audit_after], &Config.get(&1, nil)),
        do: [{Kiqside.Archiver, id} | policies],
        else: policies

    policies =
      if Config.get(:redrive, nil), do: [{Kiqside.Redrive, id} | policies], else: policies

    for {module, args} <-
          policies ++
            [
              {Kiqside.Runtime, id},
              {Kiqside.Recovery, id},
              {Kiqside.Scheduler, id},
              {Kiqside.Cron, {id, Config.get(:cron, [])}},
              {Kiqside.Supervisor, id},
              {Kiqside.Nodes, id}
            ],
        module != Kiqside.Nodes or Kiqside.Storage.backend() != Kiqside.Storage.ETS do
      Supervisor.child_spec({module, args}, id: {module, id})
    end
  end
end
