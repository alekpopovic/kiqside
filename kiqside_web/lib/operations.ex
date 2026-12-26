defmodule Kiqside.Web.Operations do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]
  alias Kiqside.Web.Panels

  def inventory(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section>
      <h2>
        {t(
          @locale,
          %{"jobs" => "Ready jobs", "scheduled" => "Schedule · UTC", "failed" => "Dead letters"}[
            @view
          ]
        )}
      </h2>
      <button phx-click="inventory-page" phx-value-n={@page - 1} disabled={@page == 0}>
        {t(@locale, "Previous")}
      </button>
      <span aria-live="polite">
        {t(@locale, "Page")} {@page + 1} · {length(@inventory)} {t(@locale, "jobs")}
      </span>
      <button
        phx-click="inventory-page"
        phx-value-n={@page + 1}
        disabled={not @next_page}
      >
        {t(@locale, "Next")}
      </button>
      <p>
        {t(
          @locale,
          "Filter this page by worker, queue or ID. Inspect an exact pending ID across pages."
        )}
      </p>
      <form :if={@view == "scheduled"} phx-change="date" phx-submit="date">
        <label>{t(@locale, "UTC date")} <input type="date" name="day" value={@day} /></label>
        <button type="button" phx-click="date" phx-value-day="">{t(@locale, "All dates")}</button>
      </form>
      <form phx-change="filter" phx-submit="lookup">
        <input
          aria-label={t(@locale, "Search jobs")}
          name="q"
          value={@q}
          placeholder={t(@locale, "Job ID, worker or queue")}
        />
        <button>
          {t(@locale, "Inspect ID")}
        </button>
      </form>
      <pre :if={@detail}>{inspect(@detail,pretty: true)}</pre>
      <% matches =
        groups(@inventory, @q) |> Enum.filter(fn {date, _} -> @day == "" or date == @day end) %>
      <p :if={matches == []}>{t(@locale, "No matching jobs on this page.")}</p>
      <.downloads locale={@locale} rows={Enum.flat_map(matches, &elem(&1, 1))} name={@view} />
      <form phx-submit="selection" data-confirm={t(@locale, "Apply to selected jobs?")}>
        <% action = if @view == "failed", do: "retry", else: "cancel" %>
        <input type="hidden" name="op" value={action} />
        <div :for={{day, rows} <- matches} style="width:100%;overflow:auto">
          <h3 :if={day != ""}>{day}</h3>
          <table>
            <thead>
              <tr>
                <th>{t(@locale, "Job ID")}</th>
                <th>{t(@locale, "Worker")}</th>
                <th>{t(@locale, "Queue")}</th>
                <th>{t(@locale, "Attempts")}</th>
                <th>{t(@locale, "Details")}</th>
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
          {t(@locale, String.capitalize(action))} {t(@locale, "selected")}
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
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <a
      :for={fmt <- [:csv, :json]}
      download={"#{@name}.#{fmt}"}
      href={"data:text/plain;base64," <> Base.encode64(Panels.export(@rows,fmt))}
    >
      {t(@locale, "Download")} {fmt}
    </a>
    """
  end

  def events(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section :if={@view == "workers"}>
      <h2>{t(@locale, "Worker nodes")}</h2>
      <p :if={@nodes == []}>{t(@locale, "No recent heartbeats")}</p>
      <article :for={n <- @nodes}>
        <b>{n["hostname"]}</b>
        · {n["processors"]} {t(@locale, "processors ·")} {div(n["memory"], 1_048_576)} {t(
          @locale,
          "MiB · VM CPU"
        )} {n["cpu"] || "—"}%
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
            data-confirm={t(@locale, "Ask the worker to stop at its next checkpoint?")}
          >
            {t(@locale, "Request stop")}
          </button>
          {if id in (n["slow"] || []), do: t(@locale, "· running beyond threshold")}
        </p>
      </article>
    </section>
    <section :if={@view == "logs"}>
      <h2>{t(@locale, "Live execution log · UTC")}</h2>
      <form phx-change="filter" phx-submit="filter">
        <input
          name="q"
          value={@q}
          aria-label={t(@locale, "Filter logs")}
          placeholder="queue:default status:ack"
        />
      </form>
      <% rows = Panels.filter(@history, @q) |> Enum.take(100) %>
      <.downloads locale={@locale} rows={rows} name="logs" />
      <p :if={rows == []}>{t(@locale, "Waiting for matching jobs")}</p>
      <p :for={r <- rows}>
        <code>
          {DateTime.from_unix!(String.to_integer(r["at"]))} · {r["status"]} · {r["queue"]} · {r[
            "worker"
          ]} · {r["id"]} · {r["duration_us"]} μs
        </code>
      </p>
    </section>
    <section :if={@view == "audit"}>
      <h2>{t(@locale, "Recent operations")}</h2>
      <p :if={@snapshot.audit == []}>{t(@locale, "No recent changes")}</p>
      <p :for={r <- @snapshot.audit}>
        {DateTime.from_unix!(r["at"])} · {r["actor"]} · {r["action"]} · {r["target"]} · {r["status"]}
      </p>
    </section>
    <section :if={@view == "alerts"}>
      <h2>{t(@locale, "Queue and worker health")}</h2>
      <p :for={node <- @nodes} :if={node["slow"] not in [nil, []]}>
        {t(@locale, "Long-running jobs on")} {node["hostname"]} · {Enum.join(node["slow"], ", ")}
      </p>
      <p>
        {@stats.dead} {t(@locale, "dead jobs ·")} {length(@nodes)} {t(@locale, "reporting nodes")}
      </p>
      <p :for={q <- @stats.queues}>
        <strong :if={@alert_depth != nil and q.size >= @alert_depth}>
          {t(@locale, "Depth warning ·")}
        </strong>
        <span>{q.name} · {q.size} {t(@locale, "pending · head age")} {q.head_age}s ·</span>
        <span>
          {t(@locale, if(q.head_age >= @threshold, do: "Over threshold", else: "Within threshold"))}
        </span>
      </p>
      <form :if={"alert_depth" in @controls and @alert_depth != nil} phx-submit="alert_depth">
        <label>
          {t(@locale, "Shared depth warning per queue")}
          <input type="number" name="depth" value={@alert_depth} min="1" max="10000000" required />
        </label>
        <button>{t(@locale, "Save warning")}</button>
      </form>
      <h3>{t(@locale, "Alert history")}</h3>
      <p :if={@alerts == []}>{t(@locale, "No recorded alerts")}</p>
      <article :for={item <- @alerts}>
        <strong>{item["queue"]} · {item["depth"]}</strong>
        <time>{DateTime.from_unix!(item["at"])}</time>
        <button
          :if={!item["actor"] and "alert_depth" in @controls}
          phx-click="ack-alert"
          phx-value-id={item["id"]}
        >
          {t(@locale, "Acknowledge")}
        </button>
        <span :if={item["actor"]}>✓ {item["actor"]} · {DateTime.from_unix!(item["ack_at"])}</span>
      </article>
      <form phx-change="threshold">
        <label>
          {t(@locale, "Session warning threshold in seconds")}
          <input type="number" min="1" name="seconds" value={@threshold} />
        </label>
      </form>
    </section>
    """
  end
end
