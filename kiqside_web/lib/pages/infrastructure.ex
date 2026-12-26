defmodule Kiqside.Web.Pages.Infrastructure do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <div :if={@view in ~w(nodes cron)} class="grid">
      <section :if={@view == "nodes"}>
        <h2 id="nodes">{t(@locale, "Nodes")}</h2>
        <p :if={length(Enum.uniq_by(@nodes, & &1["version"])) > 1} role="status">
          {t(@locale, "Mixed worker versions")}
        </p>
        <p :if={@nodes == []}>{t(@locale, "No worker heartbeats received.")}</p>
        <p :for={n <- @nodes}>
          <b>
            {if System.system_time(:second) - n["at"] > 10,
              do: t(@locale, "Delayed"),
              else: t(@locale, "Online")}
          </b>
          {n["run_queue"] || "—"} {t(@locale, "runnable ·")} {n["mailbox"] || "—"} {t(
            @locale,
            "processor messages ·"
          )} {n["hostname"]} · {length(n["active"] || [])} {t(@locale, "active ·")} {n["processors"]} {t(
            @locale,
            "processors ·"
          )} {div(
            n["memory"],
            1_048_576
          )} MiB · v{n[
            "version"
          ]}
        </p>
      </section>
      <section>
        <h2>{t(@locale, "Cron · UTC")}</h2>
        <form
          :if={"cron_write" in @controls and Kiqside.Config.get(:cron_workers, []) != []}
          phx-submit="cron_write"
          data-confirm={t(@locale, "Save schedule? Existing names are updated.")}
        >
          <input
            required
            name="name"
            placeholder={t(@locale, "Schedule name")}
            aria-label={t(@locale, "Schedule name")}
          />
          <input
            required
            name="expr"
            placeholder="0 9 * * *"
            aria-label={t(@locale, "Cron expression")}
          />
          <select name="worker" aria-label={t(@locale, "Cron worker")}>
            <option :for={w <- Kiqside.Config.get(:cron_workers, [])}>{inspect(w)}</option>
          </select>
          <button>{t(@locale, "Save schedule")}</button>
        </form>
        <p :if={@cron == []}>{t(@locale, "No scheduled tasks.")}</p>
        <p :for={{id, expr, worker, on} <- @cron}>
          {String.replace_prefix(id, "runtime-", "")} · {expr} · {worker} · {if on,
            do: t(@locale, "Enabled"),
            else: t(@locale, "Disabled")}
          <button
            :if={if(on, do: "cron_off", else: "cron_on") in @controls}
            phx-click={if on, do: "cron_off", else: "cron_on"}
            phx-value-id={id}
          >
            {t(@locale, "Toggle")}
          </button>
        </p>
      </section>
    </div>
    """
  end
end
