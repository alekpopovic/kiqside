defmodule Kiqside.Web.Pages.History do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section :if={@view == "history"}>
      <h2 id="history">{t(@locale, "Live job history")}</h2>
      <% filtered = Kiqside.Web.Panels.filter(@history, @q) %>
      <a
        :for={fmt <- [:csv, :json]}
        download={"history.#{fmt}"}
        href={"data:text/plain;base64,"<>Base.encode64(Kiqside.Web.Panels.export(filtered,fmt))}
      >
        {t(@locale, "Download")} {fmt}
      </a>
      <button phx-click="page" phx-value-n={@page - 1} disabled={@page == 0}>
        {t(@locale, "Previous")}
      </button>
      <button
        phx-click="page"
        phx-value-n={@page + 1}
        disabled={length(filtered) <= (@page + 1) * 25}
      >
        {t(@locale, "Next")}
      </button>
      <form phx-change="filter" phx-submit="lookup">
        <input
          aria-label={t(@locale, "Search")}
          name="q"
          value={@q}
          placeholder="queue:emails status:dead attempt:2"
        /><button>{t(@locale, "Look up ID")}</button>
      </form>

      <p :if={filtered == []}>{t(@locale, "No jobs match this view.")}</p>
      <ol :if={@detail} class="attempts" aria-label={t(@locale, "Attempt timeline")}>
        <li :for={
          event <- Enum.filter(Enum.reverse(@history), &(&1["id"] == (@detail[:id] || @detail["id"])))
        }>
          <time>{DateTime.from_unix!(String.to_integer(event["at"])) |> DateTime.to_iso8601()}</time>
          {event["worker"]} {t(@locale, "· Attempt")} {event["attempt"]} · {event["status"]} · {event[
            "duration_us"
          ]} μs · {event[
            "error"
          ]}
        </li>
      </ol>
      <article :if={@detail} id="job-inspector">
        <h3>{t(@locale, "Job inspector")}</h3>
        <dl>
          <div :for={{key, val} <- Map.delete(@detail, :payload)} :if={val != nil}>
            <dt><b>{key}</b></dt>
            <dd>{if is_binary(val), do: val, else: inspect(val)}</dd>
          </div>
        </dl>
        <button
          :if={assigns[:can_inspect] && !@detail[:payload]}
          phx-click="inspect-payload"
          data-confirm={t(@locale, "Reveal private job data? This is audited.")}
        >
          {t(@locale, "Show arguments or result")}
        </button>
        <pre :if={@detail[:payload] && assigns[:can_inspect]}>{@detail[:payload]}</pre>
        <button phx-click="hide-payload">{t(@locale, "Close")}</button>
      </article>
      <button
        :if={"cancel" in @controls and @detail != nil and @detail[:status] == "pending"}
        phx-click="cancel"
        phx-value-id={@detail.id}
        data-confirm={t(@locale, "Cancel pending job?")}
      >
        {t(@locale, "Cancel")}
      </button>
      <table>
        <thead>
          <tr>
            <th>ID</th>
            <th>{t(@locale, "Worker")}</th>
            <th>{t(@locale, "Queue")}</th>
            <th>{t(@locale, "Outcome")}</th>
            <th>{t(@locale, "Time (UTC)")}</th>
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
                data-confirm={t(@locale, "Retry job?")}
              >
                {t(@locale, "Retry")}
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </section>
    """
  end
end
