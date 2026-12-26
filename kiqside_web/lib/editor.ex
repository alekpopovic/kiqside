defmodule Kiqside.Web.Editor do
  @moduledoc "Build dependency-ordered steps using the host's explicit editor worker list."
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]
  def workers, do: Application.get_env(:kiqside_web, :editor_workers, [])

  def add(steps, %{"worker" => module, "name" => name, "args" => raw} = params)
      when length(steps) < 100 and is_binary(name) and byte_size(name) in 1..80 and is_binary(raw) and
             byte_size(raw) <= 8192 do
    parents = Map.get(params, "parents", [])
    names = Enum.map(steps, &elem(&1, 0))

    condition = params["condition"] || "success"

    with {:ok, deadline} <- deadline(params["deadline"]),
         true <- condition in ~w(success failure complete),
         true <- condition == "success" or parents != [],
         true <- is_list(parents) and Enum.all?(parents, &(&1 in names)) and name not in names,
         w when not is_nil(w) <- Enum.find(workers(), &(inspect(&1) == module)),
         {:ok, args} when is_list(args) <- Jason.decode(raw) do
      opts = [after: Enum.uniq(parents)]
      opts = if deadline, do: Keyword.put(opts, :deadline, deadline), else: opts
      opts = if condition == "success", do: opts, else: Keyword.put(opts, :condition, condition)

      opts =
        if params["approval"] == "on",
          do: Keyword.put(opts, :await, "approve:" <> name),
          else: opts

      {:ok, steps ++ [{name, w, args, opts}]}
    else
      _ -> :error
    end
  end

  def add(_, _), do: :error

  defp deadline(value) when value in [nil, ""], do: {:ok, nil}
  defp deadline(value) when is_integer(value) and value > 0, do: {:ok, value}

  defp deadline(value) when is_binary(value) do
    with {:ok, time} <-
           NaiveDateTime.from_iso8601(if(byte_size(value) == 16, do: value <> ":00", else: value)) do
      {:ok, DateTime.from_naive!(time, "Etc/UTC") |> DateTime.to_unix(:millisecond)}
    end
  end

  defp deadline(_), do: :error

  def definition(steps) do
    rows =
      for {name, w, args, opts} <- steps do
        %{
          name: name,
          worker: inspect(w),
          args: args,
          parents: opts[:after] || [],
          condition: opts[:condition] || "success",
          approval: opts[:await] != nil,
          deadline: opts[:deadline]
        }
      end

    Jason.encode!(%{version: 1, steps: rows}, pretty: true)
  end

  def parse(raw) when is_binary(raw) and byte_size(raw) <= 1_048_576 do
    with {:ok, %{"version" => 1, "steps" => steps}}
         when is_list(steps) and length(steps) in 1..100 <- Jason.decode(raw) do
      Enum.reduce_while(steps, {:ok, []}, &import_step/2)
    else
      _ -> :error
    end
  end

  def parse(_), do: :error

  defp import_step(%{"args" => args} = row, {:ok, steps}) when is_list(args) do
    params =
      Map.merge(row, %{
        "args" => Jason.encode!(args),
        "approval" => if(row["approval"] == true, do: "on")
      })

    with true <- Map.get(row, "approval", false) in [true, false],
         true <- Map.keys(row) -- ~w(name worker args parents condition approval deadline) == [],
         {:ok, _} = result <- add(steps, params) do
      {:cont, result}
    else
      _ -> {:halt, :error}
    end
  end

  defp import_step(_, _), do: {:halt, :error}

  def graph(steps) do
    Enum.map_reduce(steps, %{}, fn {name, _, _, opts}, seen ->
      parents = Keyword.get(opts, :after, [])
      depth = 1 + Enum.max(Enum.map(parents, &Map.fetch!(seen, &1)), fn -> -1 end)
      {{name, parents, depth, opts[:condition] || "success"}, Map.put(seen, name, depth)}
    end)
    |> elem(0)
  end

  def link(steps, parent, child) do
    names = Enum.map(steps, &elem(&1, 0))

    if child in names and parent in Enum.take_while(names, &(&1 != child)) do
      {:ok,
       Enum.map(steps, fn
         {^child, w, args, opts} ->
           {child, w, args, Keyword.update(opts, :after, [parent], &Enum.uniq(&1 ++ [parent]))}

         other ->
           other
       end)}
    else
      :error
    end
  end

  def unlink(steps, parent, child) do
    with {_, w, args, opts} <- List.keyfind(steps, child, 0),
         parents = opts[:after] || [],
         true <- parent in parents,
         left = List.delete(parents, parent),
         true <- left != [] or opts[:condition] in [nil, "success"] do
      {:ok, List.keyreplace(steps, child, 0, {child, w, args, Keyword.put(opts, :after, left)})}
    else
      _ -> :error
    end
  end

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section>
      <h2>{t(@locale, "Workflow editor")}</h2>
      <details>
        <summary>{t(@locale, "Import or export a workflow definition")}</summary>
        <p>
          {t(
            @locale,
            "Definitions include arguments. Keep downloaded files private. Import validates workers and dependencies without starting jobs."
          )}
        </p>
        <a
          :if={@draft != []}
          download="workflow.json"
          href={"data:application/json;base64,"<>Base.encode64(definition(@draft))}
        >
          {t(@locale, "Download JSON")}
        </a>
        <form phx-submit="import-flow" data-confirm={t(@locale, "Replace the current draft?")}>
          <textarea
            name="definition"
            aria-label={t(@locale, "Workflow JSON")}
            maxlength="1048576"
            required
          ></textarea>
          <button>{t(@locale, "Import draft")}</button>
        </form>
      </details>
      <details
        :if={@draft != []}
        id="workflow-board"
        phx-hook="Designer"
        data-nodes={
          Jason.encode!(for {id, parents, depth, _} <- graph(@draft), do: [id, parents, depth])
        }
      >
        <summary>{t(@locale, "Design canvas")}</summary>
        <p>{t(@locale, "Drag to move. Select a parent and then a child to connect.")}</p>
        <label>
          {t(@locale, "Diagram zoom")} <input type="range" min="40" max="160" step="10" value="100" />
        </label>
        <button type="button" data-reset>{t(@locale, "Reset positions")}</button>
        <div class="board-window">
          <div id="design-surface" class="board" phx-update="ignore"></div>
        </div>
        <svg id="design-map" class="mini" phx-update="ignore" aria-hidden="true"></svg>
      </details>
      <label :if={@draft != []}>
        {t(@locale, "Diagram zoom")}
        <input type="range" min="50" max="160" value="100" step="10" id="dag-zoom" />
      </label>
      <div
        :if={@draft != []}
        class="dag"
        tabindex="0"
        style="overflow:auto"
        aria-label={t(@locale, "Execution stages")}
      >
        <div :for={{depth, rows} <- graph(@draft) |> Enum.group_by(&elem(&1, 2)) |> Enum.sort()}>
          <small>{t(@locale, "Stage")} {depth + 1}</small>
          <article :for={{name, parents, _, condition} <- rows} draggable="true" data-step={name}>
            <b>{name}</b>
            <br />{condition}
            <div :for={parent <- parents}>
              ↳ {parent}
              <button
                type="button"
                phx-click="unlink-step"
                phx-value-parent={parent}
                phx-value-child={name}
                aria-label={"Disconnect #{parent} from #{name}"}
              >
                ×
              </button>
            </div>
          </article>
        </div>
      </div>
      <form :if={length(@draft) > 1} id="link-step" phx-submit="link-step">
        <label>
          {t(@locale, "Parent")}<select name="parent"><option :for={{n, _, _, _} <- @draft}>{n}</option></select>
        </label>
        <label>
          {t(@locale, "Child")}<select name="child"><option :for={{n, _, _, _} <- @draft}>{n}</option></select>
        </label>
        <button>{t(@locale, "Link steps")}</button><small>{t(@locale, "Or drag an earlier step onto a later one.")}</small>
      </form>
      <form :if={@draft != []} phx-submit="simulate">
        <select aria-label={t(@locale, "Assumed failure")} name="fail">
          <option value="">{t(@locale, "All succeed")}</option>
          <option :for={{n, _, _, _} <- @draft} value={n}>{t(@locale, "Fail")} {n}</option>
        </select>
        <button>{t(@locale, "Simulate")}</button>
      </form>
      <p :for={row <- @simulation}>{row.step} · {row.action} · {row.status || "waiting"}</p>
      <ol>
        <li :for={{name, w, _, opts} <- @draft}>
          {Enum.join(opts[:after], " + ")} → <b>{name}</b> · {inspect(w)}
          <span :if={opts[:await]}>{t(@locale, "· needs approval")}</span>
        </li>
      </ol>
      <form phx-submit="add-step">
        <input name="name" placeholder={t(@locale, "Unique step name")} required maxlength="80" />
        <select name="worker" aria-label={t(@locale, "Worker")}>
          <option :for={w <- workers()}>{inspect(w)}</option>
        </select>
        <input name="args" placeholder={t(@locale, "JSON arguments")} value="[]" required />
        <label :for={{name, _, _, _} <- @draft}>
          <input name="parents[]" type="checkbox" value={name} />{t(@locale, "After")} {name}
        </label>
        <select name="condition" aria-label={t(@locale, "Parent condition")}>
          <option value="success">{t(@locale, "All parents succeed")}</option>
          <option value="failure">{t(@locale, "Any parent fails")}</option>
          <option value="complete">{t(@locale, "All parents finish")}</option>
        </select>
        <label><input type="checkbox" name="approval" />{t(@locale, "Require approval")}</label>
        <label>{t(@locale, "Finish by (UTC)")} <input type="datetime-local" name="deadline" /></label>
        <button>{t(@locale, "Add step")}</button>
      </form>
      <button type="button" disabled={assigns[:undo] in [nil, []]} phx-click="undo-step">
        {t(@locale, "Undo last")}
      </button>
      <button type="button" disabled={assigns[:redo] in [nil, []]} phx-click="redo-step">
        {t(@locale, "Redo")}
      </button>
      <button :if={@draft != []} phx-click="launch" data-confirm={t(@locale, "Submit these jobs?")}>
        {t(@locale, "Run workflow")}
      </button>
      <form phx-submit="timeline">
        <input name="workflow_id" value={@selected} placeholder={t(@locale, "Workflow ID")} required />
        <button>{t(@locale, "Show timeline")}</button>
      </form>
      <div :if={@run}>
        <h3>{t(@locale, "Live execution · version")} {@run["version"]}</h3>
        <Kiqside.Web.Dependencies.graph
          :if={length(@run["steps"]) <= 150}
          locale={@locale}
          steps={@run["steps"]}
        />
        <p :if={length(@run["steps"]) > 150}>
          {t(@locale, "Large workflow · dependencies are listed on each card.")}
        </p>
        <div class="dag">
          <article :for={step <- @run["steps"]}>
            <b>{step["name"]}</b>
            <p class="pill">{step["status"] || "pending"}</p>
            <small :for={parent <- Map.get(step, "depends_on", [])}>
              ↳ {Map.get(@parents, parent, "external")}
            </small>
            <button
              :if={@run["state"] != "archived"}
              phx-click="replay-flow"
              phx-value-workflow_id={@selected}
              phx-value-name={step["name"]}
              data-confirm={t(@locale, "Run this step and its descendants again with new job IDs?")}
            >
              {t(@locale, "Replay from here")}
            </button>
          </article>
        </div>
      </div>
      <ol>
        <li :for={event <- Enum.reverse(@timeline)}>
          {DateTime.from_unix!(event["at"], :millisecond) |> DateTime.to_iso8601()} · {event["event"]} · {event[
            "job"
          ] || event["name"]}
        </li>
      </ol>
      <div :if={@selected != ""}>
        <button phx-click="pause-flow" phx-value-workflow_id={@selected}>
          {t(@locale, "Pause workflow")}
        </button>
        <button phx-click="resume-flow" phx-value-workflow_id={@selected}>
          {t(@locale, "Resume workflow")}
        </button>
      </div>
      <form phx-submit="approve">
        <input name="workflow_id" value={@selected} placeholder={t(@locale, "Workflow ID")} required />
        <input name="name" placeholder={t(@locale, "Step name")} required />
        <button>{t(@locale, "Approve step")}</button>
      </form>
    </section>
    """
  end
end
