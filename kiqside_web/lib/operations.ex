defmodule Kiqside.Web.Operations do
  use Phoenix.Component
  alias Kiqside.Web.Panels

  def inventory(assigns) do
    ~H"""
    <section>
      <h2>
        {%{"jobs" => "Ready jobs", "scheduled" => "Schedule · UTC", "failed" => "Dead letters"}[@view]}
      </h2>
      <button phx-click="inventory-page" phx-value-n={@page - 1} disabled={@page == 0}>
        Previous
      </button>
      <span aria-live="polite">Page {@page + 1} · {length(@inventory)} jobs</span>
      <button
        phx-click="inventory-page"
        phx-value-n={@page + 1}
        disabled={length(@inventory) < 100 or @page >= 10_000}
      >
        Next
      </button>
      <p>Filter this page by worker, queue or ID. Inspect an exact pending ID across pages.</p>
      <form :if={@view == "scheduled"} phx-change="date" phx-submit="date">
        <label>UTC date <input type="date" name="day" value={@day} /></label>
        <button type="button" phx-click="date" phx-value-day="">All dates</button>
      </form>
      <form phx-change="filter" phx-submit="lookup">
        <input aria-label="Search jobs" name="q" value={@q} placeholder="Job ID, worker or queue" />
        <button>
          Inspect ID
        </button>
      </form>
      <pre :if={@detail}>{inspect(@detail,pretty: true)}</pre>
      <% matches =
        groups(@inventory, @q) |> Enum.filter(fn {date, _} -> @day == "" or date == @day end) %>
      <p :if={matches == []}>No matching jobs on this page.</p>
      <.downloads rows={Enum.flat_map(matches, &elem(&1, 1))} name={@view} />
      <form phx-submit="selection" data-confirm="Apply to selected jobs?">
        <% action = if @view == "failed", do: "retry", else: "cancel" %>
        <input type="hidden" name="op" value={action} />
        <div :for={{day, rows} <- matches} style="width:100%;overflow:auto">
          <h3 :if={day != ""}>{day}</h3>
          <table>
            <thead>
              <tr>
                <th>Job ID</th>
                <th>Worker</th>
                <th>Queue</th>
                <th>Attempts</th>
                <th>Details</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={j <- rows}>
                <td>
                  <label>
                    <input :if={action in @controls} type="checkbox" name="ids[]" value={j["id"]} />{j[
                      "id"
                    ]}
                  </label>
                </td>
                <td>{j["worker"]}</td>
                <td>{j["queue"]}</td>
                <td>{j["retry_count"]}</td>
                <td>{if @view == "scheduled", do: time(j), else: j["error_category"]}</td>
              </tr>
            </tbody>
          </table>
        </div>
        <button :if={action in @controls and matches != []}>
          {String.capitalize(action)} selected
        </button>
      </form>
    </section>
    """
  end

  defp time(%{"scheduled_at" => n}) when is_number(n),
    do: DateTime.from_unix!(trunc(n)) |> DateTime.to_iso8601()

  defp time(_), do: ""

  def groups(rows, q) do
    rows
    |> Enum.filter(fn j ->
      Enum.any?(~w(id worker queue), &String.contains?(to_string(j[&1]), q))
    end)
    |> Enum.group_by(&String.slice(time(&1), 0, 10))
    |> Enum.sort()
  end

  defp downloads(assigns) do
    ~H"""
    <a
      :for={fmt <- [:csv, :json]}
      download={"#{@name}.#{fmt}"}
      href={"data:text/plain;base64," <> Base.encode64(Panels.export(@rows,fmt))}
    >
      Download {fmt}
    </a>
    """
  end

  def events(assigns) do
    ~H"""
    <section :if={@view == "workers"}>
      <h2>Worker nodes</h2>
      <p :if={@nodes == []}>No recent heartbeats</p>
      <article :for={n <- @nodes}>
        <b>{n["hostname"]}</b>
        · {n["processors"]} processors · {div(n["memory"], 1_048_576)} MiB · VM CPU {n["cpu"] || "—"}%
        <p :for={id <- n["active"] || []}>
          {id}
          <span :if={is_integer(get_in(n, ["progress", id]))}>
            <progress aria-label={"Progress for " <> id} max="100" value={n["progress"][id]}>
            </progress>
            {n["progress"][id]}%
          </span>
          <button
            :if={"stop_job" in @controls}
            phx-click="stop_job"
            phx-value-id={id}
            data-confirm="Ask the worker to stop at its next checkpoint?"
          >
            Request stop
          </button>
          {if id in (n["slow"] || []), do: "· running beyond threshold"}
        </p>
      </article>
    </section>
    <section :if={@view == "logs"}>
      <h2>Live execution log · UTC</h2>
      <form phx-change="filter" phx-submit="filter">
        <input name="q" value={@q} aria-label="Filter logs" placeholder="queue:default status:ack" />
      </form>
      <% rows = Panels.filter(@history, @q) |> Enum.take(100) %>
      <.downloads rows={rows} name="logs" />
      <p :if={rows == []}>Waiting for matching jobs</p>
      <p :for={r <- rows}>
        <code>
          {DateTime.from_unix!(String.to_integer(r["at"]))} · {r["status"]} · {r["queue"]} · {r[
            "worker"
          ]} · {r["id"]} · {r["duration_us"]} μs
        </code>
      </p>
    </section>
    <section :if={@view == "audit"}>
      <h2>Recent operations</h2>
      <p :if={@snapshot.audit == []}>No recent changes</p>
      <p :for={r <- @snapshot.audit}>
        {DateTime.from_unix!(r["at"])} · {r["actor"]} · {r["action"]} · {r["target"]} · {r["status"]}
      </p>
    </section>
    <section :if={@view == "alerts"}>
      <h2>Queue and worker health</h2>
      <p :for={node <- @nodes} :if={node["slow"] not in [nil, []]}>
        Long-running jobs on {node["hostname"]} · {Enum.join(node["slow"], ", ")}
      </p>
      <p>{@stats.dead} dead jobs · {length(@nodes)} reporting nodes</p>
      <p :for={q <- @stats.queues}>
        <strong :if={@alert_depth != nil and q.size >= @alert_depth}>Depth warning · </strong> {q.name} · {q.size} pending · head age {q.head_age}s · {if q.head_age >=
                                                                                                                                                            @threshold,
                                                                                                                                                          do:
                                                                                                                                                            "Over threshold",
                                                                                                                                                          else:
                                                                                                                                                            "Within threshold"}
      </p>
      <form :if={"alert_depth" in @controls and @alert_depth != nil} phx-submit="alert_depth">
        <label>
          Shared depth warning per queue
          <input type="number" name="depth" value={@alert_depth} min="1" max="10000000" required />
        </label>
        <button>Save warning</button>
      </form>
      <form phx-change="threshold">
        <label>
          Session warning threshold in seconds
          <input type="number" min="1" name="seconds" value={@threshold} />
        </label>
      </form>
    </section>
    """
  end
end
