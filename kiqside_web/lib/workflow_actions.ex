defmodule Kiqside.Web.WorkflowActions do
  @moduledoc false
  import Phoenix.Component, only: [assign: 2, assign: 3]
  alias Kiqside.Web.{Editor, Feed}
  import Kiqside.Web.DashboardState, only: [value: 2]

  defp save_draft(socket, steps) do
    if steps == socket.assigns.draft do
      socket
    else
      persist_draft(
        assign(socket,
          undo: Enum.take([socket.assigns.draft | socket.assigns[:undo] || []], 20),
          redo: []
        ),
        steps
      )
    end
  end

  defp persist_draft(socket, steps) do
    key = Base.url_encode64(:crypto.strong_rand_bytes(24))
    Feed.draft(socket.assigns[:audit_actor], if(steps != [], do: {key, steps}))
    assign(socket, draft: steps, draft_key: key, simulation: [], notice: nil)
  end

  def edit("import-flow", %{"definition" => raw}, socket) do
    case Editor.parse(raw) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "Invalid definition. Check version, workers and parent order.")
    end
  end

  def edit("replay-flow", %{"workflow_id" => id, "name" => name}, socket)
      when is_binary(id) and is_binary(name) do
    result = Kiqside.Flow.replay(id, name)

    Kiqside.Insights.audit(
      "replay",
      id,
      elem(result, 0),
      socket.assigns[:audit_actor] || "operator"
    )

    case result do
      {:ok, %{"id" => next}} ->
        assign(socket, selected: next, run: nil, timeline: [], notice: "Submitted #{next}")

      _ ->
        assign(socket, notice: "Replay unavailable")
    end
  end

  def edit("simulate", %{"fail" => step}, socket) do
    outcomes = if step == "", do: %{}, else: %{step => "dead"}

    case Kiqside.Flow.simulate(socket.assigns.draft, outcomes) do
      {:ok, plan} ->
        assign(socket, simulation: plan, notice: "Simulation only · no jobs submitted")

      _ ->
        assign(socket, notice: "Invalid simulation")
    end
  end

  def edit("link-step", %{"parent" => parent, "child" => child}, socket) do
    case Editor.link(socket.assigns.draft, parent, child) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "Drag an earlier step onto a later one")
    end
  end

  def edit("add-step", params, socket) do
    case Editor.add(socket.assigns.draft, params) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "Check step name, worker, dependencies and JSON arguments")
    end
  end

  def edit("unlink-step", %{"parent" => parent, "child" => child}, socket) do
    case Editor.unlink(socket.assigns.draft, parent, child) do
      {:ok, steps} -> save_draft(socket, steps)
      _ -> assign(socket, notice: "This condition needs a parent")
    end
  end

  def edit(action, _, socket) when action in ~w(undo-step redo-step) do
    {from, to} = if action == "undo-step", do: {:undo, :redo}, else: {:redo, :undo}

    case socket.assigns[from] do
      [steps | rest] ->
        socket
        |> assign(from, rest)
        |> assign(to, [socket.assigns.draft | socket.assigns[to]])
        |> persist_draft(steps)

      _ ->
        socket
    end
  end

  def edit("launch", _, socket) do
    case Kiqside.Flow.start(socket.assigns.draft, socket.assigns.draft_key) do
      {:ok, %{"id" => id}} ->
        Feed.draft(socket.assigns[:audit_actor], nil)
        Kiqside.Insights.audit("launch", id, "ok", socket.assigns[:audit_actor] || "operator")

        assign(socket,
          draft: [],
          draft_key: nil,
          undo: [],
          redo: [],
          simulation: [],
          timeline: [],
          selected: id,
          run: nil,
          notice: "Submitted #{id}"
        )

      _ ->
        assign(socket, notice: "Submission failed. Check jobs before retrying.")
    end
  end

  def edit("timeline", %{"workflow_id" => id}, socket) when is_binary(id),
    do:
      assign(socket,
        selected: id,
        run: value(Kiqside.Flow.status(id), nil),
        timeline: value(Kiqside.Flow.history(id), [])
      )

  def edit(action, %{"workflow_id" => id}, socket)
      when action in ~w(pause-flow resume-flow) and is_binary(id) do
    result = if action == "pause-flow", do: Kiqside.Flow.pause(id), else: Kiqside.Flow.resume(id)

    Kiqside.Insights.audit(
      action,
      id,
      elem(result, 0),
      socket.assigns[:audit_actor] || "operator"
    )

    assign(socket,
      selected: id,
      notice: if(match?({:ok, _}, result), do: "Workflow updated", else: "Workflow unavailable")
    )
  end

  def edit("approve", %{"workflow_id" => id, "name" => name}, socket)
      when is_binary(id) and is_binary(name) do
    result = Kiqside.Flow.approve(id, name)

    Kiqside.Insights.audit(
      "approve",
      id,
      if(result == :ok, do: "ok", else: "error"),
      socket.assigns[:audit_actor] || "operator"
    )

    assign(socket, notice: if(result == :ok, do: "Approved", else: "Approval failed"))
  end

  def edit(_, _, socket), do: assign(socket, notice: "Invalid workflow request")
end
