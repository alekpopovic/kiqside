defmodule Kiqside.Web.Pages.Queues do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def estimate(%{paused: true}, _), do: "Paused"
  def estimate(%{size: 0}, _), do: "Drained"

  def estimate(q, rates) do
    case Map.get(rates, q.name, 0) do
      0 -> "No recent completions"
      count -> "~#{ceil(q.size * 60 / count)}s to drain"
    end
  end

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section :if={@view in ["overview", "queues"]}>
      <div class="flex items-center justify-between">
        <h2 id="queues">{t(@locale, "Queues")}</h2>
        <.link :if={@view == "overview"} patch={@path <> "?view=queues"}>
          {t(@locale, "View queues →")}
        </.link>
      </div>
      <table>
        <thead>
          <tr>
            <th>{t(@locale, "Queue")}</th>
            <th>{t(@locale, "Status")}</th>
            <th>{t(@locale, "Pending")}</th>
            <th>{t(@locale, "Head age")}</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          <tr :for={q <- @stats.queues} data-drop-queue={q.name}>
            <td>
              <.link patch={@path <> "?" <> URI.encode_query(%{view: "queues", queue: q.name})}>
                {q.name}
              </.link>
            </td>
            <td>
              <span class={if q.paused, do: "pill warn", else: "pill"}>
                <i></i>{if q.paused, do: t(@locale, "Paused"), else: t(@locale, "Open")}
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
                {if q.paused, do: t(@locale, "Resume"), else: t(@locale, "Pause")}
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </section>
    <section :if={@view == "queues"}>
      <h2>{t(@locale, "Completion rate")}</h2>
      <p>
        {t(@locale, "Based on the last minute of sampled acknowledgements, assuming no new arrivals.")}
      </p>
      <% cutoff = System.system_time(:second) - 60 %>
      <% rates =
        @history
        |> Enum.filter(&(&1["status"] == "ack" and String.to_integer(&1["at"]) >= cutoff))
        |> Enum.frequencies_by(& &1["queue"]) %>
      <article
        :for={q <- Enum.filter(@stats.queues, &(&1.name == assigns[:queue_detail]))}
        id="queue-detail"
      >
        <h3>{q.name}</h3>
        <p>
          {q.size} {t(@locale, "pending · oldest")} {Map.get(q, :head_age, 0)} s · {Map.get(
            rates,
            q.name,
            0
          )}/min · {t(@locale, estimate(q, rates))}
        </p>
        <.link
          :for={view <- ~w(analytics history)}
          patch={@path <> "?" <> URI.encode_query(%{view: view, queue: q.name})}
        >
          {t(@locale, String.capitalize(view))} {t(@locale, "for")} {q.name} →
        </.link>
      </article>
      <p :for={q <- @stats.queues}>
        {q.name} · {Map.get(rates, q.name, 0)}/min · {t(@locale, estimate(q, rates))}
      </p>
    </section>
    <div :if={@view == "queues"} class="tools">
      <section :if={@admin}>
        <h2>{t(@locale, "Job actions")}</h2>
        <form
          :if={"retry" in @controls or "cancel" in @controls}
          phx-submit="bulk"
          data-confirm={t(@locale, "Apply to up to 100 jobs?")}
        >
          <input name="ids" placeholder={t(@locale, "Space-separated job IDs")} required />
          <select name="op" aria-label={t(@locale, "Bulk action")}>
            <option :if={"retry" in @controls} value="retry">{t(@locale, "retry")}</option>
            <option :if={"cancel" in @controls} value="cancel">{t(@locale, "cancel")}</option>
          </select>
          <button>{t(@locale, "Apply")}</button>
        </form>
        <form :if={"move" in @controls} id="transfer" phx-submit="move">
          <input name="job_id" placeholder={t(@locale, "Ready job IDs")} required />
          <select name="queue" aria-label={t(@locale, "Target queue")}>
            <option :for={q <- Kiqside.Config.queues()}>{q}</option>
          </select>
          <select name="position" aria-label={t(@locale, "Position")}>
            <option value="front">{t(@locale, "front")}</option>
            <option value="back">{t(@locale, "back")}</option>
          </select>
          <button>{t(@locale, "Move job")}</button>
          <span draggable="true" id="priority-handle">
            {t(@locale, "Drag IDs to a queue above to move to front")}
          </span>
        </form>
        <h2 :if={@controls != []}>{t(@locale, "Queue settings")}</h2>
        <form :if={"create_queue" in @controls} phx-submit="create_queue">
          <input
            name="queue"
            placeholder={t(@locale, "New queue name")}
            pattern="[a-z][a-z0-9_-]{0,47}"
            required
          />
          <input
            name="target"
            type="number"
            aria-label={t(@locale, "Initial processors per node")}
            min="1"
            max="100"
            required
          />
          <button>{t(@locale, "Create queue")}</button>
        </form>
        <form :if={"scale" in @controls} phx-submit="scale">
          <input name="queue" placeholder={t(@locale, "Dedicated queue")} required /><input
            name="target"
            aria-label={t(@locale, "Processors per node")}
            type="number"
            min="0"
            max="100"
            required
          /><button>{t(@locale, "Scale per node")}</button>
        </form>
        <form :if={"rate" in @controls} phx-submit="rate">
          <select name="queue" aria-label={t(@locale, "Rate limit queue")}>
            <option :for={q <- Kiqside.Config.queues()}>{q}</option>
          </select>
          <input
            type="number"
            name="target"
            aria-label={t(@locale, "Jobs per second")}
            min="0"
            max="1000000"
            required
          />
          <button>
            {t(@locale, "Set jobs per second")}
          </button>
        </form>
        <button
          :if={"drain" in @controls}
          phx-click="drain"
          phx-value-id="tenant"
          data-confirm={t(@locale, "Stop new reservations for this tenant?")}
        >
          {t(@locale, "Drain tenant")}
        </button>
        <button :if={"restart" in @controls} phx-click="restart" phx-value-id="tenant">
          {t(@locale, "Resume tenant")}
        </button>
        <details :if={"audit" in @controls}>
          <summary>{t(@locale, "Audit log")}</summary>
          <p :for={row <- @snapshot.audit}>
            {row["at"]} · {row["actor"]} · {row["action"]} · {row["target"]} · {row["status"]}
          </p>
        </details>
      </section>
      <section :if={@outbox != []}>
        <h2>{t(@locale, "Pending outbox deliveries")}</h2>
        <p :for={[seq, attempts, error, failed] <- @outbox}>
          #{seq} · {attempts} {t(@locale, "attempts ·")} {error}
          <button
            :if={failed and "outbox_retry" in @controls}
            phx-click="outbox_retry"
            phx-value-id={seq}
            data-confirm={t(@locale, "Retry delivery?")}
          >
            {t(@locale, "Retry")}
          </button>
        </p>
      </section>
    </div>
    """
  end
end
