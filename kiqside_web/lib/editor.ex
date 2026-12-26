defmodule Kiqside.Web.Editor do
  @moduledoc "Build dependency-ordered steps using the host's explicit editor worker list."
  use Phoenix.Component
  def workers, do: Application.get_env(:kiqside_web, :editor_workers, [])

  def add(steps, %{"worker" => module, "name" => name, "args" => raw} = params)
      when length(steps) < 100 and is_binary(name) and byte_size(name) in 1..80 and is_binary(raw) and
             byte_size(raw) <= 8192 do
    parents = Map.get(params, "parents", [])
    names = Enum.map(steps, &elem(&1, 0))

    with true <- is_list(parents) and Enum.all?(parents, &(&1 in names)) and name not in names,
         w when not is_nil(w) <- Enum.find(workers(), &(inspect(&1) == module)),
         {:ok, args} when is_list(args) <- Jason.decode(raw) do
      opts = [after: Enum.uniq(parents)]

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

  def panel(assigns) do
    ~H"""
    <section>
      <h2>Workflow editor</h2>
      <ol>
        <li :for={{name, w, _, opts} <- @draft}>
          {Enum.join(opts[:after], " + ")} → <b>{name}</b> · {inspect(w)}
          <span :if={opts[:await]}> · needs approval</span>
        </li>
      </ol>
      <form phx-submit="add-step">
        <input name="name" placeholder="Unique step name" required maxlength="80" />
        <select name="worker" aria-label="Worker">
          <option :for={w <- workers()}>{inspect(w)}</option>
        </select>
        <input name="args" placeholder="JSON arguments" value="[]" required />
        <label :for={{name, _, _, _} <- @draft}>
          <input name="parents[]" type="checkbox" value={name} />After {name}
        </label>
        <label><input type="checkbox" name="approval" />Require approval</label>
        <button>Add step</button>
      </form>
      <button :if={@draft != []} phx-click="undo-step">Undo last</button>
      <button :if={@draft != []} phx-click="launch" data-confirm="Submit these jobs?">
        Run workflow
      </button>
      <form phx-submit="timeline">
        <input name="workflow_id" value={@selected} placeholder="Workflow ID" required />
        <button>Show timeline</button>
      </form>
      <ol>
        <li :for={event <- Enum.reverse(@timeline)}>
          {DateTime.from_unix!(event["at"], :millisecond) |> DateTime.to_iso8601()} · {event["event"]} · {event[
            "job"
          ] || event["name"]}
        </li>
      </ol>
      <form phx-submit="approve">
        <input name="workflow_id" value={@selected} placeholder="Workflow ID" required />
        <input name="name" placeholder="Step name" required />
        <button>Approve step</button>
      </form>
    </section>
    """
  end
end
