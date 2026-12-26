defmodule Kiqside.Web.Pages.Workflow do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <div :if={@view == "workflows"}>
      <Kiqside.Web.Editor.panel
        :if={@editor}
        locale={@locale}
        simulation={@simulation}
        undo={assigns[:undo] || []}
        redo={assigns[:redo] || []}
        draft={@draft}
        timeline={@timeline}
        selected={@selected}
        run={@run}
        parents={if @run, do: Map.new(@run["steps"], &{&1["id"], &1["name"]}), else: %{}}
      />
      <section>
        <h2 id="workflows">{t(@locale, "Workflow archive")}</h2>
        <form phx-submit="archive">
          <input
            name="query"
            placeholder={t(@locale, "Step name or ID")}
            minlength="3"
            maxlength="128"
            required
          />
          <button>
            {t(@locale, "Search archive")}
          </button>
        </form>
        <p :for={step <- @archive_hits}>
          {step["workflow_id"]} · {step["name"]} · {step["id"]} · {step["status"]}
        </p>
      </section>
    </div>
    """
  end
end
