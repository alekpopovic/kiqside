defmodule Kiqside.Web.Panels do
  use Phoenix.Component

  def overview(assigns) do
    assigns = assign(assigns, :summary, Kiqside.Insights.summarize(assigns.rows))

    ~H"""
    <div class="grid">
      <article :for={{p, us} <- @summary.percentiles}>P{p} execution<strong>{us} μs</strong></article>
      <article>
        Redis memory<strong>{if @snapshot.redis_bytes, do: "#{div(@snapshot.redis_bytes,1024)} KiB",else: "—"}</strong>
      </article>
    </div>
    <section>
      <h2>Completions per second · sampled history</h2>
      <div class="chart">
        <% peak = Enum.max([1 | Enum.map(@summary.throughput, &elem(&1, 1))]) %>
        <i
          :for={{time, n} <- @summary.throughput}
          title={"#{time} · #{n}"}
          style={"height:#{100*n/peak}%"}
        >
        </i>
      </div>
      <h2>Active jobs</h2>
      <p :for={job <- @snapshot.active}>{job["queue"]} · {job["worker"]} · {job["id"]}</p>
      <h2>Workflow dependencies</h2>
      <p :for={job <- Enum.take(Enum.filter(@rows, &is_list(&1["depends_on"])), 10)}>
        {Enum.join(job["depends_on"], " + ")} → {job["id"]} · {job["status"]}
      </p>
    </section>
    """
  end

  def export(rows, :json), do: Jason.encode!(rows)

  def export(rows, :csv) do
    keys = ~w(id worker queue status duration_us at)

    Enum.join(keys, ",") <>
      "\r\n" <>
      Enum.map_join(rows, "\r\n", fn row ->
        Enum.map_join(keys, ",", fn k ->
          text = String.replace(to_string(row[k]), "\"", "\"\"")
          safe = if Regex.match?(~r/^\s*[=+@-]/, text), do: "'" <> text, else: text
          "\"" <> safe <> "\""
        end)
      end)
  end
end
