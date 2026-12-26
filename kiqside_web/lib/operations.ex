defmodule Kiqside.Web.Operations do
  use Phoenix.Component

  def inventory(assigns) do
    ~H"""
    <section>
      <h2>
        {%{"jobs" => "Ready jobs", "scheduled" => "Schedule · UTC", "failed" => "Dead letters"}[@view]}
      </h2>
      <p>Up to 100 jobs · Search the sample or look up a pending ID</p>
      <form phx-change="filter" phx-submit="lookup">
        <input aria-label="Search jobs" name="q" value={@q} placeholder="Job ID, worker or queue" />
        <button>
          Inspect ID
        </button>
      </form>
      <pre :if={@detail}>{inspect(@detail,pretty: true)}</pre>
      <p :if={@inventory == []}>No jobs in this sample.</p>
      <form phx-submit="selection" data-confirm="Apply to selected jobs?">
        <% action = if @view == "failed", do: "retry", else: "cancel" %>
        <input type="hidden" name="op" value={action} />
        <div :for={{day, rows} <- groups(@inventory, @q)} style="width:100%;overflow:auto">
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
        <button :if={action in @controls and @inventory != []}>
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

  def events(assigns) do
    ~H"""
    <section :if={@view == "workers"}>
      <h2>Worker nodes</h2>
      <p :if={@nodes == []}>No recent heartbeats</p>
      <article :for={n <- @nodes}>
        <b>{n["hostname"]}</b>
        · {n["processors"]} processors · {div(n["memory"], 1_048_576)} MiB · VM CPU {n["cpu"] || "—"}%
        <p :for={id <- n["active"] || []}>
          {id} {if id in (n["slow"] || []), do: "· running beyond threshold"}
        </p>
      </article>
    </section>
    <section :if={@view == "logs"}>
      <h2>Live execution log · UTC</h2>
      <p :if={@history == []}>Waiting for jobs</p>
      <p :for={r <- Enum.take(@history, 100)}>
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
        {q.name} · {q.size} pending · head age {q.head_age}s · {if q.head_age >= @threshold,
          do: "Over threshold",
          else: "Within threshold"}
      </p>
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
