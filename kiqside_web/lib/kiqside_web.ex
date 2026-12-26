defmodule Kiqside.Web do
  @moduledoc "Mount in an authenticated LiveView session. Mutations require an explicit authorization callback."
  use Phoenix.LiveView
  import Kiqside.Web.I18n, only: [t: 2]
  alias Kiqside.Web.Panels
  import Kiqside.Web.DashboardState, only: [refresh: 1, scoped: 2, allowed?: 3]
  import Kiqside.Web.QueueActions, only: [mutate: 4]
  import Kiqside.Web.WorkflowActions, only: [edit: 3]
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

  @navigation %{
    "sr" =>
      ~w(Pregled Redovi Istorija Tokovi Analitika Infrastruktura Poslovi Neuspeli Zakazani Radnici Dnevnik Revizija Korisnici Podešavanja Raspored Upozorenja),
    "hr" =>
      ~w(Pregled Redovi Povijest Tijekovi Analitika Infrastruktura Poslovi Neuspjeli Zakazani Radnici Dnevnik Revizija Korisnici Postavke Raspored Upozorenja)
  }
  defp label("en", _, text), do: text

  defp label(locale, key, text) do
    index = Enum.find_index(@views, &(elem(&1, 0) == key))
    Enum.at(@navigation[locale], index, text)
  end

  @impl true
  def handle_params(params, uri, socket) do
    {view, title, _} = List.keyfind(@views, params["view"], 0, hd(@views))

    queue = if is_binary(params["queue"]), do: String.slice(params["queue"], 0, 128), else: ""

    next =
      assign(socket,
        view: view,
        title: title,
        path: URI.parse(uri).path,
        inventory_page: 0,
        analytics_queue: if(view == "analytics", do: queue, else: ""),
        queue_detail: if(view == "queues", do: queue, else: ""),
        page: 0,
        q: if(view == "history" and queue != "", do: "queue:" <> queue, else: ""),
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

    locale =
      case get_connect_params(socket) do
        %{"locale" => lang} when lang in ~w(sr hr) -> lang
        _ -> "en"
      end

    {:ok,
     assign(socket,
       locale: locale,
       analytics_queue: "",
       days: 7,
       range: "all",
       threshold: 60,
       archive_hits: [],
       draft: [],
       draft_key: nil,
       undo: [],
       redo: [],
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

  def handle_event("navigation_language", %{"locale" => lang}, socket) when lang in ~w(en sr hr),
    do: {:noreply, assign(socket, locale: lang)}

  def handle_event("days", %{"days" => days}, socket) when days in ~w(1 7 30 90) do
    {:noreply, refresh(assign(socket, days: String.to_integer(days)))}
  end

  def handle_event("range", %{"range" => r} = params, socket) when r in ~w(all 300 3600 86400) do
    queue = Map.get(params, "analytics_queue", "")

    {:noreply,
     assign(socket,
       range: r,
       analytics_queue: if(is_binary(queue), do: String.slice(queue, 0, 128), else: "")
     )
     |> refresh()}
  end

  def handle_event("selection", %{"op" => action, "ids" => ids}, socket)
      when is_list(ids) and action in ~w(cancel retry) do
    mutate(socket, action, ids |> Enum.filter(&is_binary/1) |> Enum.uniq() |> Enum.take(100), nil)
  end

  def handle_event("ack-alert", %{"id" => id}, socket)
      when is_binary(id) and byte_size(id) == 16 do
    if allowed?(socket, "alert_depth", socket.assigns.tenant) do
      actor = socket.assigns[:audit_actor] || "operator"

      scoped(socket, fn ->
        result = Kiqside.Alerts.acknowledge(id, actor)
        Kiqside.Insights.audit("ack-alert", id, elem(result, 0), actor)
      end)

      {:noreply, refresh(socket)}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event("alert_depth", %{"depth" => n}, socket) when is_binary(n) do
    case Integer.parse(n) do
      {v, ""} -> mutate(socket, "alert_depth", ["tenant"], v)
      _ -> {:noreply, assign(socket, notice: "Invalid depth")}
    end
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
           undo: [],
           redo: [],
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

  def handle_event("inspect-payload", _, socket) do
    detail = socket.assigns[:detail]

    if detail && socket.assigns[:role] == "admin" &&
         allowed?(socket, "accounts", socket.assigns.tenant) do
      id = detail[:id] || detail["id"]

      info =
        scoped(socket, fn ->
          Kiqside.Insights.audit("inspect-payload", id, "view", socket.assigns.audit_actor)

          case Kiqside.pending(id) do
            {:ok, job} ->
              %{arguments: job.args}

            _ ->
              case Kiqside.result(id) do
                {:ok, value} -> %{result: value}
                _ -> %{result: :unavailable}
              end
          end
        end)

      {:noreply,
       assign(socket,
         detail:
           Map.put(
             detail,
             :payload,
             inspect(info, pretty: true, limit: 30, printable_limit: 2048)
           )
       )}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event("hide-payload", _, socket) do
    {:noreply, assign(socket, detail: nil)}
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
      when action in ~w(pause resume retry cancel stop_job scale move rate cron_on cron_off drain restart outbox_retry) and
             is_binary(id) do
    mutate(socket, action, [id], params["target"])
  end

  def handle_event(action, params, socket)
      when action in ~w(import-flow replay-flow add-step undo-step redo-step unlink-step simulate link-step launch timeline approve pause-flow resume-flow) do
    if allowed?(socket, "workflow", socket.assigns[:tenant]) do
      {:noreply, scoped(socket, fn -> edit(action, params, socket) end)}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  def handle_event(_, _, socket), do: {:noreply, assign(socket, notice: "Invalid request")}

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
          next_page: false,
          threshold: 60,
          alert_depth: nil,
          accounts: nil,
          manager: false,
          simulation: [],
          selected: "",
          draft: [],
          timeline: [],
          queue_detail: "",
          locale: "en",
          analytics_queue: "",
          days: 7,
          range: "all",
          recorded: nil,
          run: nil,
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
    <main
      lang={@locale}
      id="ks"
      data-theme={@theme}
      data-user={@audit_actor}
      data-tenant={@tenant}
      data-view={@view}
    >
      <style>
        <%= Phoenix.HTML.raw(@css) %>
      </style>

      <div class="shell">
        <div class="rail">
          <div class="brand flex items-center gap-3">{Phoenix.HTML.raw(@mark)}Kiqside</div>
          <nav aria-label={t(@locale, "Dashboard")} lang={@locale}>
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
              {label(@locale, key, label)}
            </.link>
          </nav>
          <div :if={@logout_form} class="account">
            <span class="avatar">{String.upcase(String.first(@audit_actor))}</span>
            <div class="min-w-0 flex-1">
              <b class="block truncate">{@audit_actor}</b><small>{@role}</small>
            </div>
            <button form={@logout_form}>{t(@locale, "Sign out")}</button>
          </div>
        </div>
        <div class="content min-w-0">
          <header class="flex flex-wrap items-center justify-between gap-3">
            <div>
              <small>{t(@locale, "Operations /")} {@tenant || t(@locale, "Default")}</small>
              <h1>{label(@locale, @view, @title)}</h1>
            </div>
            <div class="flex flex-wrap items-center gap-3">
              <.link id="search-jobs" patch={@path <> "?view=jobs"}>
                {t(@locale, "Search · Ctrl K")}
              </.link>
              <span :if={@stats} class="pill"><i></i> {t(@locale, "Live · 2s")}</span>
              <form phx-change="theme">
                <label>
                  {t(@locale, "Theme")}
                  <select name="theme">
                    <option :for={m <- ~w(system light dark)} selected={m == @theme} value={m}>
                      {t(@locale, m)}
                    </option>
                  </select>
                </label>
              </form>
              <form :if={@tenants != []} phx-change="tenant">
                <label>
                  {t(@locale, "Tenant")}
                  <select name="tenant">
                    <option value="">{t(@locale, "Default")}</option>
                    <option :for={t <- @tenants} selected={t == @tenant}>{t}</option>
                  </select>
                </label>
              </form>
            </div>
          </header>
          <Kiqside.Web.Admin.render
            :if={@view == "users" and @manager}
            locale={@locale}
            data={@accounts}
          />
          <section :if={@view == "settings"}>
            <h2>{t(@locale, "Dashboard preferences")}</h2>
            <form phx-change="navigation_language">
              <label>
                {t(@locale, "Navigation language")}
                <select name="locale">
                  <option
                    :for={{id, name} <- [{"en", "English"}, {"sr", "Srpski"}, {"hr", "Hrvatski"}]}
                    selected={@locale == id}
                    value={id}
                  >
                    {name}
                  </option>
                </select>
              </label>
            </form>
            <button type="button" id="notify-dead">{t(@locale, "Enable desktop alerts")}</button>
            <span id="notify-state" phx-update="ignore" role="status"></span>
            <h2>{t(@locale, "Runtime settings")}</h2>
            <p>{t(@locale, "Store ·")} {inspect(Kiqside.Storage.backend())}</p>
            <p>{t(@locale, "Batch size ·")} {Kiqside.Config.get(:batch_size, 1)}</p>
            <p>
              {t(@locale, "Workflow result retention ·")} {Kiqside.Config.get(:result_ttl, 86400)} {t(
                @locale,
                "seconds"
              )}
            </p>
            <.link patch={@path <> "?view=queues"}>
              {t(@locale, "Configure queue capacity and limits →")}
            </.link>
            <form id="layout-preference">
              <label>
                {t(@locale, "First overview metric")}
                <select id="leading-widget" name="leading">
                  <option :for={label <- ~w(Running Scheduled Dead Nodes)} value={label}>
                    {t(@locale, label)}
                  </option>
                </select>
              </label>
              <label :for={label <- ~w(Running Scheduled Dead Nodes)}>
                <input type="checkbox" name="metric" value={label} checked /> {t(@locale, "Show")} {t(
                  @locale,
                  label
                )}
              </label>
              <div
                :for={{label, index} <- Enum.with_index(~w(Running Scheduled Dead Nodes))}
                data-layout-row={label}
              >
                <b>{t(@locale, label)}</b>
                <label>
                  {t(@locale, "Position")}<select data-order>
                  <option
                      :for={n <- 1..4}
                      selected={index + 1 == n}
                      value={n}
                    >{n}</option>
                </select>
                </label>
                <label>
                  {t(@locale, "Width")}<select data-span><option value="1">1×</option><option value="2">2×</option></select>
                </label>
              </div>
              <button type="button" data-preference="widget">{t(@locale, "Save layout")}</button>
            </form>
          </section>
          <div :if={@view in ~w(history jobs scheduled failed logs)} class="flex flex-wrap gap-3">
            <button type="button" data-preference="save">{t(@locale, "Save filter")}</button>
            <button type="button" data-preference="load">{t(@locale, "Load filter")}</button>
            <button type="button" data-preference="forget">{t(@locale, "Forget filter")}</button>
          </div>
          <span id="preference-status" aria-live="polite" phx-update="ignore"></span>
          <aside aria-live="polite" data-dead={@stats && @stats.dead}>
            <p :if={@notice} role="status">{t(@locale, @notice)}</p>
            <p :if={@stats && @stats.dead > 0}>
              {@stats.dead} {t(@locale, "dead jobs ·")}
              <.link patch={@path <> "?view=history"}>{t(@locale, "Review history")}</.link>
            </p>

            <p :for={q <- Enum.filter(if(@stats, do: @stats.queues, else: []), & &1.paused)}>
              {t(@locale, "Processing paused ·")} {q.name}
            </p>
            <p :for={{id, count} <- Panels.duplicates(@history)}>
              {t(@locale, "Repeated acknowledgement ·")} {id} ({count})
            </p>
          </aside>

          <p :if={!@stats} role="alert">{t(@locale, "Statistics unavailable. Retrying…")}</p>
          <div :if={@stats}>
            <Kiqside.Web.Operations.inventory
              :if={@view in ~w(jobs failed scheduled)}
              locale={@locale}
              view={@view}
              inventory={@inventory}
              next_page={@next_page}
              page={@inventory_page}
              day={@day}
              controls={@controls}
              q={@q}
              detail={@detail}
            />
            <Kiqside.Web.Operations.events
              :if={@view in ~w(workers logs alerts) or (@view == "audit" and "audit" in @controls)}
              locale={@locale}
              view={@view}
              nodes={@nodes}
              history={@history}
              stats={@stats}
              threshold={@threshold}
              alerts={assigns[:alerts] || []}
              alert_depth={@alert_depth}
              controls={@controls}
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
                <span class="metric" data-label={label}>{t(@locale, label)}</span><strong>{count}</strong>
              </article>
            </div>
            <section :if={@view in ~w(overview queues) and assigns[:quota] not in [nil, {0, 0}]}>
              <h2>{t(@locale, "Tenant usage")}</h2>
              <%= for {name,used,limit} <- [{"Outstanding",@stats[:outstanding],elem(@quota,0)},{"Concurrent",@stats.active,elem(@quota,1)}], limit>0 and is_integer(used) do %>
                <p>
                  {t(@locale, name)} · {used} / {limit}
                  <meter min="0" max={limit} value={min(used, limit)} aria-label={t(@locale, name)}>
                  </meter>
                </p>
              <% end %>
            </section>
            <Panels.activity :if={@view == "overview"} locale={@locale} rows={@history} />
            <Kiqside.Web.Pages.Queues.panel
              :if={@view in ~w(overview queues)}
              locale={@locale}
              admin={@admin}
              controls={@controls}
              queue_detail={@queue_detail}
              outbox={@outbox}
              history={@history}
              path={@path}
              snapshot={@snapshot}
              stats={@stats}
              view={@view}
            />
            <Kiqside.Web.Pages.Workflow.panel
              :if={@view == "workflows"}
              locale={@locale}
              archive_hits={@archive_hits}
              undo={assigns[:undo] || []}
              redo={assigns[:redo] || []}
              draft={@draft}
              editor={@editor}
              selected={@selected}
              simulation={@simulation}
              timeline={@timeline}
              run={@run}
              view={@view}
            />
            <Kiqside.Web.Pages.Analytics.panel
              :if={@view == "analytics"}
              locale={@locale}
              detail={@detail}
              history={@history}
              analytics_queue={@analytics_queue}
              queue_names={Enum.map(@stats.queues, & &1.name)}
              days={@days}
              recorded={@recorded}
              range={@range}
              snapshot={@snapshot}
              view={@view}
            />
            <Kiqside.Web.Pages.History.panel
              :if={@view == "history"}
              can_inspect={@manager and @role == "admin"}
              locale={@locale}
              controls={@controls}
              detail={@detail}
              history={@history}
              page={@page}
              q={@q}
              view={@view}
            />
            <Kiqside.Web.Pages.Infrastructure.panel
              :if={@view in ~w(nodes cron)}
              locale={@locale}
              controls={@controls}
              cron={@cron}
              nodes={@nodes}
              view={@view}
            />
          </div>
        </div>
      </div>
    </main>
    """
  end
end
