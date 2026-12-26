defmodule Kiqside.Web.Dependencies do
  @moduledoc "Layered dependency graph for ordered execution steps, with a text equivalent in the step cards."
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def layout(steps) do
    {nodes, levels} =
      Enum.reduce(steps, {%{}, %{}}, fn step, {nodes, levels} ->
        parents = for id <- step["depends_on"] || [], parent = nodes[id], do: parent
        level = 1 + Enum.max(Enum.map(parents, & &1.level), fn -> -1 end)
        index = Map.get(levels, level, 0)

        node = %{
          level: level,
          x: 10 + level * 216,
          y: 12 + index * 88,
          name: step["name"],
          status: step["status"] || "pending",
          parents: Enum.map(parents, &{&1.x + 168, &1.y + 30})
        }

        {Map.put(nodes, step["id"], node), Map.put(levels, level, index + 1)}
      end)

    %{
      nodes: Enum.map(steps, &nodes[&1["id"]]),
      width: max(1, map_size(levels)) * 216,
      height: Enum.max(Map.values(levels), fn -> 1 end) * 88
    }
  end

  def graph(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")
    assigns = assign(assigns, :graph, layout(assigns.steps))

    ~H"""
    <div
      id="live-graph"
      tabindex="0"
      role="region"
      aria-label={t(@locale, "Workflow dependency diagram")}
      style="overflow:auto;max-height:32rem"
    >
      <svg width={@graph.width} height={@graph.height} aria-hidden="true">
        <defs>
          <marker
            id="edge-tip"
            viewBox="0 0 10 10"
            refX="9"
            refY="5"
            markerWidth="5"
            markerHeight="5"
            orient="auto"
          >
            <path d="M0 0 L10 5 L0 10 Z" fill="var(--accent)" />
          </marker>
        </defs>
        <g :for={n <- @graph.nodes} fill="none" stroke="var(--accent)" stroke-width="2">
          <path
            :for={{x, y} <- n.parents}
            d={"M#{x} #{y} C#{x+28} #{y} #{n.x-28} #{n.y+30} #{n.x-2} #{n.y+30}"}
            marker-end="url(#edge-tip)"
          />
        </g>
        <g :for={n <- @graph.nodes} transform={"translate(#{n.x},#{n.y})"}>
          <title>{n.name} · {n.status}</title>
          <rect width="168" height="60" rx="12" fill="var(--card)" stroke="var(--line)" />
          <circle cx="15" cy="19" r="5" fill={color(n.status)} />
          <text x="26" y="24" fill="var(--ink)" font-weight="600">{String.slice(n.name, 0, 15)}</text>
          <text x="14" y="46" fill="var(--muted)">{n.status}</text>
        </g>
      </svg>
    </div>
    """
  end

  defp color(status) when status in ["ok", "ack", "success"], do: "var(--good)"
  defp color(status) when status in ["dead", "cancelled", "failed"], do: "#e34c60"
  defp color(_), do: "var(--accent)"
end
