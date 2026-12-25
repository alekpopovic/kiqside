defmodule Kiqside.Web do
  @moduledoc "Mount in an authenticated LiveView session. Mutations require an explicit authorization callback."
  use Phoenix.LiveView
  @impl true
  def mount(_, _, socket) do
    if connected?(socket), do: :timer.send_interval(2000, :refresh)
    {:ok, refresh(assign(socket, q: "", detail: nil, notice: nil))}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, refresh(socket)}

  defp refresh(socket) do
    cron = Enum.map(Kiqside.Config.get(:cron, []), fn {expr, w, _, _} -> {expr, inspect(w)} end)

    assign(socket,
      stats: value(Kiqside.stats(), nil),
      history: value(Kiqside.History.list(200), []),
      nodes: value(Kiqside.Nodes.list(), []),
      cron: cron,
      admin: allowed?(socket)
    )
  end

  defp value({:ok, v}, _), do: v
  defp value(_, fallback), do: fallback

  defp allowed?(socket) do
    case Application.get_env(:kiqside_web, :authorize) do
      {m, f} -> apply(m, f, [socket]) == true
      _ -> false
    end
  end

  @impl true
  def handle_event("filter", %{"q" => q}, socket),
    do: {:noreply, assign(socket, q: String.trim(q), detail: nil, notice: nil)}

  def handle_event("lookup", %{"q" => query}, socket) do
    id = String.trim(query)

    detail =
      case Kiqside.pending(id) do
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

  def handle_event(action, %{"id" => id}, socket) when action in ~w(pause resume retry cancel) do
    if allowed?(socket) do
      result =
        case action do
          "pause" -> Kiqside.pause(id)
          "resume" -> Kiqside.resume(id)
          "retry" -> Kiqside.retry_dead(id)
          "cancel" -> Kiqside.cancel(id)
        end

      msg = if result == {:ok, 1}, do: "Change applied", else: "No change confirmed"
      {:noreply, refresh(assign(socket, notice: msg, detail: nil))}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  defp visible(rows, q),
    do:
      Enum.filter(rows, fn row ->
        Enum.any?(~w(worker queue id status), &String.contains?(to_string(row[&1]), q))
      end)

  @impl true
  def render(assigns) do
    assigns =
      Map.merge(
        %{history: [], nodes: [], cron: [], admin: false, detail: nil, notice: nil, q: ""},
        assigns
      )

    ~H"""
    <main id="ks">
      <style phx-no-curly-interpolation>
        #ks{color-scheme:light dark;--bg:#f1f5f9;--ink:#152c40;--card:white;--accent:#006859;font:15px/1.6 system-ui;background:var(--bg);color:var(--ink);padding:clamp(12px,4vw,46px);border-radius:20px}
        @media(prefers-color-scheme:dark){#ks{--bg:#102030;--ink:#edf5ff;--card:#1b3042;--accent:#57e0ca}}
        #ks article,#ks section{background:var(--card);border-radius:14px;padding:18px;overflow:auto;margin:12px 0}
        #ks .grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(175px,1fr));gap:12px}
        #ks strong,#ks h1{font-size:28px;display:block;font-weight:700}#ks h2{font-weight:650;font-size:18px;margin-bottom:10px}
        #ks table{width:100%;text-align:left}#ks td,#ks th{padding:6px;white-space:nowrap}
        #ks input,#ks button{border:1px solid currentColor;border-radius:7px;background:var(--card);color:var(--accent);padding:6px 12px;margin:4px}
        #ks button{cursor:pointer}#ks input{width:min(420px,75%);color:inherit}
        #ks .chart{height:80px;display:flex;align-items:end;gap:3px}#ks .chart i{flex:1;min-height:2px;background:var(--accent)}
      </style>
      <h1>Kiqside</h1>
      <p :if={!@stats} role="alert">Statistics unavailable. Retrying…</p>
      <div :if={@stats}>
        <div class="grid">
          <article :for={
            {label, count} <- [
              {"Running", @stats.active},
              {"Scheduled", @stats.scheduled},
              {"Dead", @stats.dead},
              {"Nodes", length(@nodes)}
            ]
          }>
            {label}<strong>{count}</strong>
          </article>
        </div>
        <section>
          <h2>Queues</h2>
          <table>
            <thead>
              <tr>
                <th>Queue</th>
                <th>Status</th>
                <th>Pending</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={q <- @stats.queues}>
                <td>{q.name}</td>
                <td>{if q.paused, do: "Paused", else: "Open"}</td>
                <td>{q.size}</td>
                <td>
                  <button
                    :if={@admin}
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
        <section>
          <h2>Recent duration · microseconds</h2>
          <div class="chart">
            <% peak = Enum.max([1 | Enum.map(Enum.take(@history, 60), & &1["duration_us"])]) %>
            <i
              :for={r <- Enum.reverse(Enum.take(@history, 60))}
              title={"#{r["id"]} · #{r["duration_us"]} μs"}
              style={"height:#{100*r["duration_us"]/peak}%"}
            >
            </i>
          </div>
        </section>
        <section>
          <h2>Job history</h2>
          <form phx-change="filter" phx-submit="lookup">
            <input
              aria-label="Search"
              name="q"
              value={@q}
              placeholder="Filter by queue, status, worker or ID"
            /><button>Look up ID</button>
          </form>
          <p role="status">{@notice}</p>
          <pre :if={@detail}>{inspect(@detail,pretty: true)}</pre>
          <button
            :if={@admin and @detail != nil and @detail[:status] == "pending"}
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
              <tr :for={r <- visible(@history, @q)}>
                <td>{r["id"]}</td>
                <td>{r["worker"]}</td>
                <td>{r["queue"]}</td>
                <td>{r["status"]}</td>
                <td>{DateTime.from_unix!(String.to_integer(r["at"]))}</td>
                <td>
                  <button
                    :if={@admin and r["status"] == "dead"}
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
        <div class="grid">
          <section>
            <h2>Nodes</h2>
            <p :for={n <- @nodes}>
              {n["hostname"]} · {n["processors"]} processors · {div(n["memory"], 1_048_576)} MiB · v{n[
                "version"
              ]}
            </p>
          </section>
          <section>
            <h2>Cron · UTC</h2>
            <p :for={{expr, worker} <- @cron}>{expr} · {worker}</p>
          </section>
        </div>
      </div>
    </main>
    """
  end
end
