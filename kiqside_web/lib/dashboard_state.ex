defmodule Kiqside.Web.DashboardState do
  @moduledoc false
  import Phoenix.Component, only: [assign: 2]
  alias Kiqside.Web.{Editor, Feed}

  def refresh(socket) do
    tenant = socket.assigns.tenant

    if tenant && not allowed?(socket, "tenant", tenant) do
      load(
        assign(socket,
          archive_hits: [],
          draft: [],
          draft_key: nil,
          undo: [],
          redo: [],
          simulation: [],
          timeline: [],
          selected: "",
          tenant: nil,
          detail: nil,
          q: "",
          page: 0,
          inventory_page: 0,
          day: "",
          notice: "Access denied"
        )
      )
    else
      scoped(socket, fn -> load(socket) end)
    end
  end

  def scoped(socket, fun) do
    case socket.assigns[:tenant] do
      nil -> fun.()
      id -> Kiqside.Tenant.run(id, fun)
    end
  end

  defp load(socket) do
    view = socket.assigns[:view] || "overview"

    socket =
      if view == "workflows" and socket.assigns.draft == [] and
           allowed?(socket, "workflow", socket.assigns.tenant) do
        case Feed.draft(socket.assigns[:audit_actor], :read) do
          {key, steps} -> assign(socket, draft: steps, draft_key: key)
          nil -> socket
        end
      else
        socket
      end

    cron = if view in ~w(nodes cron), do: Kiqside.Runtime.entries(), else: []

    history =
      if view in ~w(overview history analytics failed logs jobs alerts queues),
        do: Feed.fetch(:history, fn -> value(Kiqside.History.list(1000), []) end),
        else: []

    snapshot =
      if view in ~w(queues analytics workers jobs audit alerts),
        do: Feed.fetch(:snapshot, &Kiqside.Insights.snapshot/0),
        else: %{active: [], audit: [], redis_bytes: nil}

    kind = %{"jobs" => :ready, "failed" => :dead, "scheduled" => :scheduled}[view]

    {inventory, next_page} =
      if kind do
        page = socket.assigns[:inventory_page] || 0

        case Feed.fetch({kind, page}, fn -> Kiqside.Inventory.page(kind, page) end) do
          {:ok, jobs, more} -> {jobs, more}
          _ -> {[], false}
        end
      else
        {[], false}
      end

    recorded =
      if view == "analytics" do
        if store = Application.get_env(:kiqside_web, :activity) do
          days = socket.assigns[:days] || 7
          queue = socket.assigns[:analytics_queue] || ""
          Feed.fetch({:recorded, days, queue}, fn -> store.read(days, queue) end)
        end
      end

    selected = socket.assigns[:selected]

    run =
      if view == "workflows" and selected not in ["", nil] and
           allowed?(socket, "workflow", socket.assigns.tenant) do
        value(Kiqside.Flow.status(selected), nil)
      end

    accounts = Application.get_env(:kiqside_web, :accounts)

    manager =
      accounts != nil and socket.assigns.tenant == nil and allowed?(socket, "accounts", nil)

    assign(socket,
      quota: {Kiqside.Admission.limit(), Kiqside.Admission.concurrency()},
      alerts: if(view == "alerts", do: value(Kiqside.Alerts.recent(), []), else: []),
      alert_depth: Kiqside.Runtime.get("alert_depth") || Kiqside.Config.get(:alert_depth, nil),
      manager: manager,
      accounts: if(manager and view == "users", do: accounts.list()),
      inventory: inventory,
      next_page: next_page,
      controls:
        Enum.filter(
          ~w(alert_depth create_queue scale rate drain restart retry cancel stop_job move pause resume cron_write cron_on cron_off outbox_retry audit),
          &allowed?(socket, &1, socket.assigns.tenant)
        ),
      editor: allowed?(socket, "workflow", socket.assigns.tenant) and Editor.workers() != [],
      outbox: if(view == "queues", do: outbox(socket), else: []),
      stats: Feed.fetch(:stats, fn -> value(Kiqside.stats(), nil) end),
      snapshot: snapshot,
      history: history,
      recorded: recorded,
      run: run,
      timeline:
        if(run,
          do:
            Feed.fetch({:timeline, selected}, fn -> value(Kiqside.Flow.history(selected), []) end),
          else: []
        ),
      nodes:
        if(view in ~w(overview nodes workers alerts),
          do: Feed.fetch(:nodes, fn -> value(Kiqside.Nodes.list(), []) end),
          else: []
        ),
      cron: cron,
      tenants: Enum.filter(Kiqside.Config.get(:tenants, []), &allowed?(socket, "tenant", &1)),
      admin:
        Enum.any?(
          ~w(pause resume retry cancel stop_job scale move rate cron_on cron_off drain restart outbox_retry),
          &allowed?(socket, &1, socket.assigns.tenant)
        )
    )
  end

  defp outbox(socket) do
    if allowed?(socket, "outbox", socket.assigns.tenant) && Kiqside.Config.get(:outbox_repo, nil) do
      value(apply(Kiqside.Outbox, :list, [Application.fetch_env!(:kiqside, :outbox_repo)]), [])
    else
      []
    end
  rescue
    _ -> []
  end

  def value({:ok, v}, _), do: v
  def value(_, fallback), do: fallback

  def allowed?(socket, action, tenant) do
    case Application.get_env(:kiqside_web, :authorize) do
      {m, f} ->
        if Code.ensure_loaded?(m) and function_exported?(m, f, 3),
          do: apply(m, f, [socket, action, tenant]) == true,
          else:
            action in ~w(pause resume retry cancel scale) and function_exported?(m, f, 1) and
              apply(m, f, [socket]) == true

      _ ->
        false
    end
  end
end
