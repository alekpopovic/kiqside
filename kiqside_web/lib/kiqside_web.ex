defmodule Kiqside.Web do
  @moduledoc "Mount in an authenticated LiveView session. Mutations require an explicit authorization callback."
  use Phoenix.LiveView
  alias Kiqside.Web.{Editor, Feed, Panels}
  @external_resource Path.expand("../priv/dashboard.css", __DIR__)
  @styles File.read!(hd(@external_resource))
  @external_resource Path.expand("../priv/mark.svg", __DIR__)
  @mark File.read!(Path.expand("../priv/mark.svg", __DIR__))
  @views [
    {"overview", "Overview", "M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z"},
    {"queues", "Queues", "M3 5h18v5H3z M3 14h18v5H3z M6 7.5h2 M6 16.5h2"},
    {"history", "Job history", "M3 11a9 9 0 1 1 2 7 M3 5v6h6 M12 7v5l4 2"},
    {"workflows", "Workflows",
     "M3 3h6v6H3z M15 15h6v6h-6z M6 9v6q0 3 3 3h6 M15 3h6v6h-6z M9 6h6"},
    {"analytics", "Analytics", "M4 20V10 M12 20V4 M20 20v-7"},
    {"nodes", "Infrastructure", "M8 3h8v6H8z M12 9v4 M5 16v-3h14v3 M2 16h6v5H2z M16 16h6v5h-6z"},
    {"jobs", "Jobs", "M3 5h18v15H3z M7 10h10 M7 15h7"},
    {"failed", "Failed jobs", "M12 3L2 21h20z M12 10v4 M12 17v1"},
    {"scheduled", "Scheduled", "M3 5h18v16H3z M3 10h18 M8 3v4 M16 3v4"},
    {"workers", "Workers", "M3 4h18v16H3z M5 12h3l2-5 4 10 2-5h3"},
    {"logs", "Live log", "M3 5h18v14H3z M7 9l3 3-3 3 M13 15h4"},
    {"audit", "Audit log", "M5 4h14v17H5z M8 12l3 3 5-6"},
    {"users", "Users", "M8 11a4 4 0 1 1 0-8 4 4 0 1 1 0 8 M2 21v-3q6-8 12 0v3 M18 8v6 M15 11h6"},
    {"settings", "Settings", "M3 6h18 M3 12h18 M3 18h18 M7 4v4 M15 10v4 M11 16v4"},
    {"cron", "Cron", "M12 3a9 9 0 1 1 0 18 9 9 0 1 1 0-18 M12 7v5h5"},
    {"alerts", "Alerts", "M4 17h16l-2-4V9a6 6 0 0 0-12 0v4z M10 21h4"}
  ]

  @impl true
  def handle_params(params, uri, socket) do
    {view, title, _} = List.keyfind(@views, params["view"], 0, hd(@views))

    next =
      assign(socket,
        view: view,
        title: title,
        path: URI.parse(uri).path,
        inventory_page: 0,
        day: "",
        detail: nil,
        page_title: title <> " · Kiqside"
      )

    {:noreply, if(Map.has_key?(socket.assigns, :tenant), do: refresh(next), else: next)}
  end

  @impl true
  def mount(_, _, socket) do
    if connected?(socket) do
      case Application.get_env(:kiqside_web, :pubsub) do
        nil -> :timer.send_interval(2000, :refresh)
        bus -> Phoenix.PubSub.subscribe(bus, "kiqside:refresh")
      end
    end

    theme =
      case get_connect_params(socket) do
        %{"theme" => mode} when mode in ~w(light dark system) -> mode
        _ -> "system"
      end

    {:ok,
     assign(socket,
       range: "all",
       threshold: 60,
       archive_hits: [],
       draft: [],
       draft_key: nil,
       simulation: [],
       timeline: [],
       selected: "",
       theme: theme,
       tenant: nil,
       q: "",
       page: 0,
       inventory_page: 0,
       day: "",
       detail: nil,
       notice: nil
     )}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, refresh(socket)}

  defp refresh(socket) do
    tenant = socket.assigns.tenant

    if tenant && not allowed?(socket, "tenant", tenant) do
      load(
        assign(socket,
          archive_hits: [],
          draft: [],
          draft_key: nil,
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

  defp scoped(socket, fun) do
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
      if view in ~w(overview history analytics failed logs jobs alerts),
        do: Feed.fetch(:history, fn -> value(Kiqside.History.list(1000), []) end),
        else: []

    snapshot =
      if view in ~w(queues analytics workers jobs audit alerts),
        do: Feed.fetch(:snapshot, &Kiqside.Insights.snapshot/0),
        else: %{active: [], audit: [], redis_bytes: nil}

    kind = %{"jobs" => :ready, "failed" => :dead, "scheduled" => :scheduled}[view]

    inventory =
      if kind do
        page = socket.assigns[:inventory_page] || 0
        Feed.fetch({kind, page}, fn -> value(Kiqside.Inventory.list(kind, page), []) end)
      else
        []
      end

    accounts = Application.get_env(:kiqside_web, :accounts)

    manager =
      accounts != nil and socket.assigns.tenant == nil and allowed?(socket, "accounts", nil)

    assign(socket,
      manager: manager,
      accounts: if(manager and view == "users", do: accounts.list()),
      inventory: inventory,
      controls:
        Enum.filter(
          ~w(create_queue scale rate drain restart retry cancel move pause resume cron_write cron_on cron_off outbox_retry audit),
          &allowed?(socket, &1, socket.assigns.tenant)
        ),
      editor: allowed?(socket, "workflow", socket.assigns.tenant) and Editor.workers() != [],
      outbox: if(view == "queues", do: outbox(socket), else: []),
      stats: Feed.fetch(:stats, fn -> value(Kiqside.stats(), nil) end),
      snapshot: snapshot,
      history: history,
      nodes:
        if(view in ~w(overview nodes workers alerts),
          do: Feed.fetch(:nodes, fn -> value(Kiqside.Nodes.list(), []) end),
          else: []
        ),
      cron: cron,
      tenants: Enum.filter(Kiqside.Config.get(:tenants, []), &allowed?(socket, "tenant", &1)),
      admin:
        Enum.any?(
          ~w(pause resume retry cancel scale move rate cron_on cron_off drain restart outbox_retry),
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

  defp value({:ok, v}, _), do: v
  defp value(_, fallback), do: fallback

  defp allowed?(socket, action, tenant) do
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

  @impl true
  def handle_event("cron_write", %{"name" => id, "expr" => expr, "worker" => worker}, socket)
      when is_binary(id) do
    mutate(socket, "cron_write", [id], {expr, worker})
  end

  def handle_event("account", params, socket) do
    mod = Application.get_env(:kiqside_web, :accounts)

    if mod != nil and socket.assigns[:tenant] == nil and allowed?(socket, "accounts", nil) do
      message = mod.change(params)

      Kiqside.Insights.audit(
        "account",
        params["name"] || "session",
        message,
        socket.assigns[:audit_actor]
      )

      {:noreply,
       assign(socket, notice: message, accounts: mod.list()) |> push_event("clear-secrets", %{})}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event("range", %{"range" => r}, socket) when r in ~w(all 300 3600 86400),
    do: {:noreply, assign(socket, range: r)}

  def handle_event("selection", %{"op" => action, "ids" => ids}, socket)
      when is_list(ids) and action in ~w(cancel retry) do
    mutate(socket, action, ids |> Enum.filter(&is_binary/1) |> Enum.uniq() |> Enum.take(100), nil)
  end

  def handle_event("threshold", %{"seconds" => n}, socket) when is_binary(n) do
    case Integer.parse(n) do
      {v, ""} when v > 0 -> {:noreply, assign(socket, threshold: v)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("theme", %{"theme" => mode}, socket) when mode in ~w(system light dark),
    do: {:noreply, assign(socket, theme: mode)}

  def handle_event("tenant", %{"tenant" => id}, socket) do
    if id == "" or (id in Kiqside.Config.get(:tenants, []) and allowed?(socket, "tenant", id)) do
      {:noreply,
       refresh(
         assign(socket,
           archive_hits: [],
           draft: [],
           draft_key: nil,
           simulation: [],
           timeline: [],
           selected: "",
           tenant: if(id != "", do: id),
           page: 0,
           inventory_page: 0,
           day: "",
           detail: nil,
           notice: nil,
           q: ""
         )
       )}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event("archive", %{"query" => q}, socket)
      when is_binary(q) and byte_size(q) in 3..128 do
    hits = scoped(socket, fn -> Kiqside.Archiver.search(q) |> Enum.take(50) end)
    {:noreply, assign(socket, archive_hits: hits)}
  rescue
    _ -> {:noreply, assign(socket, notice: "Archive unavailable")}
  end

  def handle_event("filter", %{"q" => q}, socket) when is_binary(q),
    do: {:noreply, assign(socket, page: 0, q: String.trim(q), detail: nil, notice: nil)}

  def handle_event("inventory-page", %{"n" => n}, socket) when is_binary(n) do
    case Integer.parse(n) do
      {page, ""} when page in 0..10_000 ->
        {:noreply, refresh(assign(socket, inventory_page: page, detail: nil))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("date", %{"day" => day}, socket) when is_binary(day) and byte_size(day) <= 10,
    do: {:noreply, assign(socket, day: day)}

  def handle_event("page", %{"n" => n}, socket) when is_binary(n) do
    case Integer.parse(n) do
      {page, ""} -> {:noreply, assign(socket, page: min(max(page, 0), 39))}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("lookup", %{"q" => query}, socket) when is_binary(query) do
    id = String.trim(query)

    detail =
      case scoped(socket, fn -> Kiqside.pending(id) end) do
        {:ok, j} ->
          %{
            id: j.id,
            queue: j.queue,
            worker: inspect(j.worker),
            attempt: j.retry_count,
            status: "pending",
            scheduled: j.scheduled_at
          }

        _ ->
          Enum.find(socket.assigns.history, &(&1["id"] == id))
      end

    {:noreply,
     assign(socket, detail: detail, notice: if(detail, do: nil, else: "No matching job"))}
  end

  def handle_event("bulk", %{"op" => action, "ids" => ids}, socket)
      when action in ~w(retry cancel) and is_binary(ids) do
    mutate(socket, action, ids |> String.split() |> Enum.uniq() |> Enum.take(100), nil)
  end

  def handle_event("move", %{"job_id" => id, "queue" => q, "position" => pos}, socket)
      when is_binary(id) and is_binary(q) and pos in ["front", "back"],
      do: mutate(socket, "move", id |> String.split() |> Enum.uniq() |> Enum.take(100), {q, pos})

  def handle_event("rate", %{"queue" => q, "target" => target}, socket) when is_binary(q),
    do: mutate(socket, "rate", [q], target)

  def handle_event("create_queue", %{"queue" => q, "target" => target}, socket)
      when is_binary(q) and is_binary(target) do
    mutate(socket, "create_queue", [q], target)
  end

  def handle_event("scale", %{"queue" => q, "target" => target}, socket) when is_binary(q),
    do: mutate(socket, "scale", [q], target)

  def handle_event(action, %{"id" => id} = params, socket)
      when action in ~w(pause resume retry cancel scale move rate cron_on cron_off drain restart outbox_retry) and
             is_binary(id) do
    mutate(socket, action, [id], params["target"])
  end

  def handle_event(action, params, socket)
      when action in ~w(add-step undo-step simulate link-step launch timeline approve pause-flow resume-flow) do
    if allowed?(socket, "workflow", socket.assigns[:tenant]) do
      {:noreply, scoped(socket, fn -> edit(action, params, socket) end)}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event(_, _, socket), do: {:noreply, assign(socket, notice: "Invalid request")}

  defp save_draft(socket, steps) do
    key = Base.url_encode64(:crypto.strong_rand_bytes(24))
    Feed.draft(socket.assigns[:audit_actor], if(steps != [], do: {key, steps}))
    assign(socket, draft: steps, draft_key: key, simulation: [], notice: nil)
  end

  defp edit("simulate", %{"fail" => step}, socket) do
    outcomes = if step == "", do: %{}, else: %{step => "dead"}

    case Kiqside.Flow.simulate(socket.assigns.draft, outcomes) do
      {:ok, plan} ->
        assign(socket, simulation: plan, notice: "Simulation only · no jobs submitted")

      _ ->
        assign(socket, notice: "Invalid simulation")
    end
  end

  defp edit("link-step", %{"parent" => parent, "child" => child}, socket) do
    case Editor.link(socket.assigns.draft, parent, child) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "Drag an earlier step onto a later one")
    end
  end

  defp edit("add-step", params, socket) do
    case Editor.add(socket.assigns.draft, params) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "Check step name, worker, dependencies and JSON arguments")
    end
  end

  defp edit("undo-step", _, socket),
    do: save_draft(socket, Enum.drop(socket.assigns.draft, -1))

  defp edit("launch", _, socket) do
    case Kiqside.Flow.start(socket.assigns.draft, socket.assigns.draft_key) do
      {:ok, %{"id" => id}} ->
        Feed.draft(socket.assigns[:audit_actor], nil)
        Kiqside.Insights.audit("launch", id, "ok", socket.assigns[:audit_actor] || "operator")

        assign(socket,
          draft: [],
          draft_key: nil,
          simulation: [],
          timeline: [],
          selected: id,
          notice: "Submitted #{id}"
        )

      _ ->
        assign(socket, notice: "Submission failed. Check jobs before retrying.")
    end
  end

  defp edit("timeline", %{"workflow_id" => id}, socket) when is_binary(id),
    do: assign(socket, selected: id, timeline: value(Kiqside.Flow.history(id), []))

  defp edit(action, %{"workflow_id" => id}, socket)
       when action in ~w(pause-flow resume-flow) and is_binary(id) do
    result = if action == "pause-flow", do: Kiqside.Flow.pause(id), else: Kiqside.Flow.resume(id)

    Kiqside.Insights.audit(
      action,
      id,
      elem(result, 0),
      socket.assigns[:audit_actor] || "operator"
    )

    assign(socket,
      selected: id,
      notice: if(match?({:ok, _}, result), do: "Workflow updated", else: "Workflow unavailable")
    )
  end

  defp edit("approve", %{"workflow_id" => id, "name" => name}, socket)
       when is_binary(id) and is_binary(name) do
    result = Kiqside.Flow.approve(id, name)

    Kiqside.Insights.audit(
      "approve",
      id,
      if(result == :ok, do: "ok", else: "error"),
      socket.assigns[:audit_actor] || "operator"
    )

    assign(socket, notice: if(result == :ok, do: "Approved", else: "Approval failed"))
  end

  defp edit(_, _, socket), do: assign(socket, notice: "Invalid workflow request")

  defp mutate(socket, action, ids, target) do
    if allowed?(socket, action, socket.assigns[:tenant]) do
      actor = to_string(socket.assigns[:audit_actor] || "operator")

      count =
        scoped(socket, fn ->
          Enum.count(ids, fn id ->
            result = operation(action, id, target)
            Kiqside.Insights.audit(action, id, elem(result, 0), actor)
            match?({:ok, _}, result) and result != {:ok, 0}
          end)
        end)

      {:noreply, refresh(assign(socket, notice: "#{count} operations confirmed", detail: nil))}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  defp operation("move", id, {q, pos}),
    do: Kiqside.move(id, q, if(pos == "front", do: :front, else: :back))

  defp operation("move", _, _), do: {:error, :invalid_target}

  defp operation("rate", id, target) when is_binary(target) do
    case Integer.parse(target) do
      {n, ""} -> Kiqside.Runtime.set_rate(id, n)
      _ -> {:error, :invalid_rate}
    end
  end

  defp operation("rate", _, _), do: {:error, :invalid_rate}
  defp operation("cron_write", id, {expr, worker}), do: Kiqside.Calendar.save(id, expr, worker)
  defp operation("cron_on", id, _), do: Kiqside.Runtime.set_cron(id, true)
  defp operation("cron_off", id, _), do: Kiqside.Runtime.set_cron(id, false)
  defp operation("drain", _, _), do: Kiqside.Runtime.suspend(true)
  defp operation("restart", _, _), do: Kiqside.Runtime.suspend(false)

  defp operation("outbox_retry", id, _) do
    with {n, ""} <- Integer.parse(id),
         {:ok, repo} <- Application.fetch_env(:kiqside, :outbox_repo) do
      apply(Kiqside.Outbox, :retry, [repo, n])
    else
      _ -> {:error, :invalid_outbox}
    end
  end

  defp operation("pause", id, _), do: Kiqside.pause(id)
  defp operation("resume", id, _), do: Kiqside.resume(id)
  defp operation("cancel", id, _), do: Kiqside.cancel(id)
  defp operation("retry", id, _), do: Kiqside.retry_dead(id)

  defp operation("create_queue", id, target) do
    case Integer.parse(target) do
      {n, ""} -> Kiqside.Runtime.create_queue(id, n)
      _ -> {:error, :invalid_target}
    end
  end

  defp operation("scale", id, target) do
    case Integer.parse(if(is_binary(target), do: target, else: "")) do
      {n, ""} when n in 0..100 -> Kiqside.Runtime.set_capacity(id, n)
      _ -> {:error, :invalid_target}
    end
  end

  @impl true
  def render(assigns) do
    assigns =
      Map.merge(
        %{
          archive_hits: [],
          controls: [],
          editor: false,
          outbox: [],
          inventory: [],
          threshold: 60,
          accounts: nil,
          manager: false,
          range: "all",
          css: @styles,
          views: @views,
          view: "overview",
          path: "/",
          title: "Overview",
          mark: @mark,
          role: nil,
          audit_actor: nil,
          logout_form: nil,
          theme: "system",
          tenant: nil,
          tenants: [],
          snapshot: %{active: [], redis_bytes: nil, audit: []},
          page: 0,
          inventory_page: 0,
          day: "",
          history: [],
          nodes: [],
          cron: [],
          admin: false,
          detail: nil,
          notice: nil,
          q: ""
        },
        assigns
      )

    ~H"""
    <main id="ks" data-theme={@theme}>
      <style>
        <%= Phoenix.HTML.raw(@css) %>
      </style>

      <div class="shell">
        <div class="rail">
          <div class="brand flex items-center gap-3">{Phoenix.HTML.raw(@mark)}Kiqside</div>
          <nav aria-label="Dashboard">
            <.link
              :for={{key, label, icon} <- @views}
              :if={(key != "audit" or "audit" in @controls) and (key != "users" or @manager)}
              patch={@path <> "?view=" <> key}
              aria-current={if @view == key, do: "page"}
              class="flex items-center gap-3 rounded-lg px-3 py-3"
            >
              <svg
                width="19"
                height="19"
                viewBox="0 0 24 24"
                stroke="currentColor"
                stroke-linecap="round"
                stroke-linejoin="round"
                stroke-width="1.7"
                fill="none"
                aria-hidden="true"
              >
                <path d={icon} />
              </svg>
              {label}
            </.link>
          </nav>
          <div :if={@logout_form} class="account">
            <span class="avatar">{String.upcase(String.first(@audit_actor))}</span>
            <div class="min-w-0 flex-1">
              <b class="block truncate">{@audit_actor}</b><small>{@role}</small>
            </div>
            <button form={@logout_form}>Sign out</button>
          </div>
        </div>
        <div class="content min-w-0">
          <header class="flex flex-wrap items-center justify-between gap-3">
            <div>
              <small>Operations / {@tenant || "Default"}</small>
              <h1>{@title}</h1>
            </div>
            <div class="flex flex-wrap items-center gap-3">
              <.link id="search-jobs" patch={@path <> "?view=jobs"}>Search · Ctrl K</.link>
              <span :if={@stats} class="pill"><i></i> Live · 2s</span>
              <form phx-change="theme">
                <label>
                  Theme
                  <select name="theme">
                    <option :for={m <- ~w(system light dark)} selected={m == @theme}>{m}</option>
                  </select>
                </label>
              </form>
              <form :if={@tenants != []} phx-change="tenant">
                <label>
                  Tenant
                  <select name="tenant">
                    <option value="">Default</option>
                    <option :for={t <- @tenants} selected={t == @tenant}>{t}</option>
                  </select>
                </label>
              </form>
            </div>
          </header>
          <Kiqside.Web.Admin.render :if={@view == "users" and @manager} data={@accounts} />
          <section :if={@view == "settings"}>
            <h2>Runtime settings</h2>
            <p>Store · {inspect(Kiqside.Storage.backend())}</p>
            <p>Batch size · {Kiqside.Config.get(:batch_size, 1)}</p>
            <p>Workflow result retention · {Kiqside.Config.get(:result_ttl, 86400)} seconds</p>
            <.link patch={@path <> "?view=queues"}>Configure queue capacity and limits →</.link>
          </section>
          <aside aria-live="polite">
            <p :if={@notice} role="status">{@notice}</p>
            <p :if={@stats && @stats.dead > 0}>
              {@stats.dead} dead jobs · <.link patch={@path <> "?view=history"}>Review history</.link>
            </p>

            <p :for={q <- Enum.filter(if(@stats, do: @stats.queues, else: []), & &1.paused)}>
              Processing paused · {q.name}
            </p>
            <p :for={{id, count} <- Panels.duplicates(@history)}>
              Repeated acknowledgement · {id} ({count})
            </p>
          </aside>

          <p :if={!@stats} role="alert">Statistics unavailable. Retrying…</p>
          <div :if={@stats}>
            <Kiqside.Web.Operations.inventory
              :if={@view in ~w(jobs failed scheduled)}
              view={@view}
              inventory={@inventory}
              page={@inventory_page}
              day={@day}
              controls={@controls}
              q={@q}
              detail={@detail}
            />
            <Kiqside.Web.Operations.events
              :if={@view in ~w(workers logs alerts) or (@view == "audit" and "audit" in @controls)}
              view={@view}
              nodes={@nodes}
              history={@history}
              stats={@stats}
              threshold={@threshold}
              q={@q}
              snapshot={@snapshot}
            />
            <div :if={@view == "overview"} class="grid metrics">
              <article :for={
                {label, count} <- [
                  {"Running", @stats.active},
                  {"Scheduled", @stats.scheduled},
                  {"Dead", @stats.dead},
                  {"Nodes", length(@nodes)}
                ]
              }>
                <span class="metric" data-label={label}>{label}</span><strong>{count}</strong>
              </article>
            </div>
            <Panels.activity :if={@view == "overview"} rows={@history} />
            <section :if={@view in ["overview", "queues"]}>
              <div class="flex items-center justify-between">
                <h2 id="queues">Queues</h2>
                <.link :if={@view == "overview"} patch={@path <> "?view=queues"}>View queues →</.link>
              </div>
              <table>
                <thead>
                  <tr>
                    <th>Queue</th>
                    <th>Status</th>
                    <th>Pending</th>
                    <th>Head age</th>
                    <th></th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={q <- @stats.queues} data-drop-queue={q.name}>
                    <td>{q.name}</td>
                    <td>
                      <span class={if q.paused, do: "pill warn", else: "pill"}>
                        <i></i>{if q.paused, do: "Paused", else: "Open"}
                      </span>
                    </td>
                    <td>{q.size}</td>
                    <td>{Map.get(q, :head_age, 0)} s</td>
                    <td>
                      <button
                        :if={if(q.paused, do: "resume", else: "pause") in @controls}
                        phx-click={if q.paused, do: "resume", else: "pause"}
                        phx-value-id={q.name}
                      >
                        {if q.paused, do: "Resume", else: "Pause"}
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </section>
            <div :if={@view == "queues"} class="tools">
              <section :if={@admin}>
                <h2>Job actions</h2>
                <form
                  :if={"retry" in @controls or "cancel" in @controls}
                  phx-submit="bulk"
                  data-confirm="Apply to up to 100 jobs?"
                >
                  <input name="ids" placeholder="Space-separated job IDs" required />
                  <select name="op" aria-label="Bulk action">
                    <option :if={"retry" in @controls}>retry</option>
                    <option :if={"cancel" in @controls}>cancel</option>
                  </select>
                  <button>Apply</button>
                </form>
                <form :if={"move" in @controls} id="transfer" phx-submit="move">
                  <input name="job_id" placeholder="Ready job IDs" required />
                  <select name="queue" aria-label="Target queue">
                    <option :for={q <- Kiqside.Config.queues()}>{q}</option>
                  </select>
                  <select name="position" aria-label="Position">
                    <option>front</option>
                    <option>back</option>
                  </select>
                  <button>Move job</button>
                  <span :if={@admin} draggable="true" id="priority-handle">
                    Drag IDs to a queue above to move to front
                  </span>
                </form>
                <h2 :if={@controls != []}>Queue settings</h2>
                <form :if={"create_queue" in @controls} phx-submit="create_queue">
                  <input
                    name="queue"
                    placeholder="New queue name"
                    pattern="[a-z][a-z0-9_-]{0,47}"
                    required
                  />
                  <input
                    name="target"
                    type="number"
                    aria-label="Initial processors per node"
                    min="1"
                    max="100"
                    required
                  />
                  <button>Create queue</button>
                </form>
                <form :if={"scale" in @controls} phx-submit="scale">
                  <input name="queue" placeholder="Dedicated queue" required /><input
                    name="target"
                    aria-label="Processors per node"
                    type="number"
                    min="0"
                    max="100"
                    required
                  /><button>Scale per node</button>
                </form>
                <form :if={"rate" in @controls} phx-submit="rate">
                  <select name="queue" aria-label="Rate limit queue">
                    <option :for={q <- Kiqside.Config.queues()}>{q}</option>
                  </select>
                  <input
                    type="number"
                    name="target"
                    aria-label="Jobs per second"
                    min="0"
                    max="1000000"
                    required
                  />
                  <button>
                    Set jobs per second
                  </button>
                </form>
                <button
                  :if={"drain" in @controls}
                  phx-click="drain"
                  phx-value-id="tenant"
                  data-confirm="Stop new reservations for this tenant?"
                >
                  Drain tenant
                </button>
                <button :if={"restart" in @controls} phx-click="restart" phx-value-id="tenant">
                  Resume tenant
                </button>
                <details :if={"audit" in @controls}>
                  <summary>Audit log</summary>
                  <p :for={row <- @snapshot.audit}>
                    {row["at"]} · {row["actor"]} · {row["action"]} · {row["target"]} · {row["status"]}
                  </p>
                </details>
              </section>
              <section :if={@outbox != []}>
                <h2>Pending outbox deliveries</h2>
                <p :for={[seq, attempts, error, failed] <- @outbox}>
                  #{seq} · {attempts} attempts · {error}
                  <button
                    :if={failed and "outbox_retry" in @controls}
                    phx-click="outbox_retry"
                    phx-value-id={seq}
                    data-confirm="Retry delivery?"
                  >
                    Retry
                  </button>
                </p>
              </section>
            </div>
            <div :if={@view == "workflows"}>
              <Editor.panel
                :if={@editor}
                simulation={@simulation}
                draft={@draft}
                timeline={@timeline}
                selected={@selected}
              />
              <section>
                <h2 id="workflows">Workflow archive</h2>
                <form phx-submit="archive">
                  <input
                    name="query"
                    placeholder="Step name or ID"
                    minlength="3"
                    maxlength="128"
                    required
                  />
                  <button>
                    Search archive
                  </button>
                </form>
                <p :for={step <- @archive_hits}>
                  {step["workflow_id"]} · {step["name"]} · {step["id"]} · {step["status"]}
                </p>
              </section>
            </div>
            <form :if={@view == "analytics"} phx-change="range">
              <label>
                History window
                <select name="range">
                  <option
                    :for={
                      {n, label} <- [
                        {"all", "Last 1,000 attempts"},
                        {"300", "5 minutes"},
                        {"3600", "1 hour"},
                        {"86400", "24 hours"}
                      ]
                    }
                    selected={@range == n}
                    value={n}
                  >
                    {label}
                  </option>
                </select>
              </label>
            </form>
            <% sample =
              if @range == "all",
                do: @history,
                else:
                  Enum.filter(
                    @history,
                    &(String.to_integer(&1["at"]) >=
                        System.system_time(:second) - String.to_integer(@range))
                  ) %>
            <Panels.overview :if={@view == "analytics"} rows={sample} snapshot={@snapshot} />
            <pre :if={@view == "analytics" and @detail != nil}>{inspect(@detail,pretty: true)}</pre>
            <section :if={@view == "analytics"}>
              <h2>Recent duration · microseconds</h2>
              <div class="chart">
                <% peak = Enum.max([1 | Enum.map(Enum.take(sample, 60), & &1["duration_us"])]) %>
                <i
                  :for={r <- Enum.reverse(Enum.take(sample, 60))}
                  title={"#{r["id"]} · #{r["duration_us"]} μs"}
                  style={"height:#{100*r["duration_us"]/peak}%"}
                >
                </i>
              </div>
            </section>
            <section :if={@view == "history"}>
              <h2 id="history">Live job history</h2>
              <% filtered = Panels.filter(@history, @q) %>
              <a
                :for={fmt <- [:csv, :json]}
                download={"history.#{fmt}"}
                href={"data:text/plain;base64,"<>Base.encode64(Panels.export(filtered,fmt))}
              >
                Download {fmt}
              </a>
              <button phx-click="page" phx-value-n={@page - 1} disabled={@page == 0}>Previous</button>
              <button
                phx-click="page"
                phx-value-n={@page + 1}
                disabled={length(filtered) <= (@page + 1) * 25}
              >
                Next
              </button>
              <form phx-change="filter" phx-submit="lookup">
                <input
                  aria-label="Search"
                  name="q"
                  value={@q}
                  placeholder="queue:emails status:dead attempt:2"
                /><button>Look up ID</button>
              </form>

              <p :if={filtered == []}>No jobs match this view.</p>
              <ol :if={@detail}>
                <li :for={
                  event <- Enum.filter(@history, &(&1["id"] == (@detail[:id] || @detail["id"])))
                }>
                  Attempt {event["attempt"]} · {event["status"]} · {event["duration_us"]} μs · {event[
                    "error"
                  ]}
                </li>
              </ol>
              <pre :if={@detail}>{inspect(@detail,pretty: true)}</pre>
              <button
                :if={"cancel" in @controls and @detail != nil and @detail[:status] == "pending"}
                phx-click="cancel"
                phx-value-id={@detail.id}
                data-confirm="Cancel pending job?"
              >
                Cancel
              </button>
              <table>
                <thead>
                  <tr>
                    <th>ID</th>
                    <th>Worker</th>
                    <th>Queue</th>
                    <th>Outcome</th>
                    <th>Time (UTC)</th>
                    <th></th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={r <- Enum.slice(filtered, @page * 25, 25)}>
                    <td><button phx-click="lookup" phx-value-q={r["id"]}>{r["id"]}</button></td>
                    <td>{r["worker"]}</td>
                    <td>{r["queue"]}</td>
                    <td>{r["status"]} {r["error"]}</td>
                    <td>{DateTime.from_unix!(String.to_integer(r["at"]))}</td>
                    <td>
                      <button
                        :if={"retry" in @controls and r["status"] == "dead"}
                        phx-click="retry"
                        phx-value-id={r["id"]}
                        data-confirm="Retry job?"
                      >
                        Retry
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </section>
            <div :if={@view in ~w(nodes cron)} class="grid">
              <section :if={@view == "nodes"}>
                <h2 id="nodes">Nodes</h2>
                <p :if={@nodes == []}>No worker heartbeats received.</p>
                <p :for={n <- @nodes}>
                  <b>
                    {if System.system_time(:second) - n["at"] > 10, do: "Delayed", else: "Online"}
                  </b>
                  {n["hostname"]} · {length(n["active"] || [])} active · {n["processors"]} processors · {div(
                    n["memory"],
                    1_048_576
                  )} MiB · v{n[
                    "version"
                  ]}
                </p>
              </section>
              <section>
                <h2>Cron · UTC</h2>
                <form
                  :if={"cron_write" in @controls and Kiqside.Config.get(:cron_workers, []) != []}
                  phx-submit="cron_write"
                  data-confirm="Save schedule? Existing names are updated."
                >
                  <input required name="name" placeholder="Schedule name" aria-label="Schedule name" />
                  <input required name="expr" placeholder="0 9 * * *" aria-label="Cron expression" />
                  <select name="worker" aria-label="Cron worker">
                    <option :for={w <- Kiqside.Config.get(:cron_workers, [])}>{inspect(w)}</option>
                  </select>
                  <button>Save schedule</button>
                </form>
                <p :if={@cron == []}>No scheduled tasks.</p>
                <p :for={{id, expr, worker, on} <- @cron}>
                  {String.replace_prefix(id, "runtime-", "")} · {expr} · {worker} · {if on,
                    do: "Enabled",
                    else: "Disabled"}
                  <button
                    :if={if(on, do: "cron_off", else: "cron_on") in @controls}
                    phx-click={if on, do: "cron_off", else: "cron_on"}
                    phx-value-id={id}
                  >
                    Toggle
                  </button>
                </p>
              </section>
            </div>
          </div>
        </div>
      </div>
    </main>
    """
  end
end
