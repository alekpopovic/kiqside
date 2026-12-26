defmodule Kiqside.Web.Pages.History do
  use Phoenix.Component

  def panel(assigns) do
    ~H"""
    <section :if={@view == "history"}>
      <h2 id="history">Live job history</h2>
      <% filtered = Kiqside.Web.Panels.filter(@history, @q) %>
      <a
        :for={fmt <- [:csv, :json]}
        download={"history.#{fmt}"}
        href={"data:text/plain;base64,"<>Base.encode64(Kiqside.Web.Panels.export(filtered,fmt))}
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
      <ol :if={@detail} class="attempts" aria-label="Attempt timeline">
        <li :for={
          event <- Enum.filter(Enum.reverse(@history), &(&1["id"] == (@detail[:id] || @detail["id"])))
        }>
          <time>{DateTime.from_unix!(String.to_integer(event["at"])) |> DateTime.to_iso8601()}</time>
          {event["worker"]} · Attempt {event["attempt"]} · {event["status"]} · {event["duration_us"]} μs · {event[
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
    """
  end
end
