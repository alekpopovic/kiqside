defmodule Kiqside.Web.Panels do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def performance(rows) do
    rows
    |> Enum.group_by(& &1["queue"])
    |> Enum.map(fn {queue, events} ->
      stats = Kiqside.Insights.summarize(events)

      {queue, length(events), Enum.count(events, &(&1["status"] == "dead")),
       stats.percentiles[95]}
    end)
  end

  def slowest(rows) do
    rows
    |> Enum.group_by(& &1["worker"])
    |> Enum.map(fn {worker, events} ->
      {worker, Kiqside.Insights.summarize(events).percentiles[95],
       Enum.count(events, &(&1["status"] == "dead"))}
    end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
    |> Enum.take(10)
  end

  def activity(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")
    counts = Enum.frequencies_by(assigns.rows, & &1["status"])
    total = length(assigns.rows)
    ack = Map.get(counts, "ack", 0)
    dead = Map.get(counts, "dead", 0)

    assigns =
      assign(assigns,
        total: total,
        ack: ack,
        dead: dead,
        rate: Float.round(ack * 100 / max(total, 1), 1),
        durations: Enum.reverse(Enum.take(assigns.rows, 60))
      )

    ~H"""
    <div class="activity">
      <section>
        <h2>{t(@locale, "Execution time")}</h2>
        <small>
          {t(@locale, "Latest")} {length(@durations)} {t(@locale, "attempts · microseconds")}
        </small>
        <% peak = Enum.max([1 | Enum.map(@durations, & &1["duration_us"])]) %>
        <div class="chart" role="img" aria-label={t(@locale, "Execution durations")}>
          <p :if={@total == 0}>{t(@locale, "Waiting for the first job")}</p>
          <i
            :for={r <- @durations}
            title={"#{r["worker"]} · #{r["duration_us"]} μs"}
            style={"height:#{100*r["duration_us"]/peak}%"}
          >
          </i>
        </div>
        <div class="flex justify-between">
          <small>{t(@locale, "Oldest")}</small><small>{t(@locale, "Latest")}</small>
        </div>
      </section>
      <section>
        <h2>{t(@locale, "Job outcomes")}</h2>
        <small>{t(@locale, "Last")} {@total} {t(@locale, "recorded attempts")}</small>
        <div class="flex flex-wrap items-center justify-around gap-4 py-5">
          <div class="ring-chart" style={"--rate:#{@rate}%"}>
            <b>{if @total > 0, do: "#{@rate}%", else: "—"}</b>
          </div>
          <div class="legend">
            <div>{t(@locale, "Completed")} <b>{@ack}</b></div>
            <div>{t(@locale, "Dead")} <b>{@dead}</b></div>
            <div>{t(@locale, "Other")} <b>{@total - @ack - @dead}</b></div>
          </div>
        </div>
      </section>
    </div>
    """
  end

  def overview(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")
    assigns = assign(assigns, :summary, Kiqside.Insights.summarize(assigns.rows))

    ~H"""
    <div class="grid">
      <article :for={{p, us} <- @summary.percentiles}>
        P{p} {t(@locale, "execution")}<strong>{us} μs</strong>
      </article>
      <article>
        {t(@locale, "Redis memory")}<strong>{if @snapshot.redis_bytes, do: "#{div(@snapshot.redis_bytes,1024)} KiB",else: "—"}</strong>
      </article>
    </div>
    <section>
      <h2>{t(@locale, "Completions per second · sampled history")}</h2>
      <div class="chart">
        <% peak = Enum.max([1 | Enum.map(@summary.throughput, &elem(&1, 1))]) %>
        <i
          :for={{time, n} <- @summary.throughput}
          title={"#{time} · #{n}"}
          style={"height:#{100*n/peak}%"}
        >
        </i>
      </div>
      <h2>{t(@locale, "Queue performance")}</h2>
      <table>
        <thead>
          <tr>
            <th>{t(@locale, "Queue")}</th>
            <th>{t(@locale, "Attempts")}</th>
            <th>{t(@locale, "Failed")}</th>
            <th>P95</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{q, n, failed, p} <- performance(@rows)}>
            <td>{q}</td>
            <td>{n}</td>
            <td>{failed}</td>
            <td>{p} μs</td>
          </tr>
        </tbody>
      </table>
      <h2>{t(@locale, "Slowest workers")}</h2>
      <table>
        <thead>
          <tr>
            <th>{t(@locale, "Worker")}</th>
            <th>P95</th>
            <th>{t(@locale, "Failed")}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{w, p, d} <- slowest(@rows)}>
            <td>{w}</td>
            <td>{p} μs</td>
            <td>{d}</td>
          </tr>
        </tbody>
      </table>
      <h2>{t(@locale, "Failure categories")}</h2>
      <p :for={
        {category, n} <-
          Enum.frequencies_by(
            Enum.filter(@rows, &(&1["status"] == "dead")),
            &(&1["category"] || "unclassified")
          )
      }>
        {category} · {n}
      </p>
      <h2>{t(@locale, "Active workers")}</h2>
      <p :for={{worker, n} <- Enum.frequencies_by(@snapshot.active, & &1["worker"])}>
        {worker} · {n} {t(@locale, "running")}
      </p>
      <h2>{t(@locale, "Active jobs")}</h2>
      <p :for={job <- @snapshot.active}>{job["queue"]} · {job["worker"]} · {job["id"]}</p>
      <h2>{t(@locale, "Workflow dependencies")}</h2>
      <details :for={job <- Enum.take(Enum.filter(@rows, &(&1["depends_on"] not in [nil, []])), 30)}>
        <summary>{job["worker"]} · {job["id"]} · {job["status"]}</summary>
        <div :for={id <- job["depends_on"]}>
          <button phx-click="lookup" phx-value-q={id}>{id}</button>
          → <button phx-click="lookup" phx-value-q={job["id"]}>{job["id"]}</button>
        </div>
      </details>
    </section>
    """
  end

  def duplicates(rows) do
    rows
    |> Enum.filter(&(&1["status"] == "ack" and is_binary(&1["id"])))
    |> Enum.frequencies_by(& &1["id"])
    |> Enum.filter(&(elem(&1, 1) > 1))
    |> Enum.take(10)
  end

  def filter(rows, q) do
    terms = String.split(String.downcase(q))
    Enum.filter(rows, fn row -> Enum.all?(terms, &matches?(row, &1)) end)
  end

  defp matches?(row, term) do
    fields = ~w(id queue worker status attempt workflow_id workflow_step category)

    case String.split(term, ":", parts: 2) do
      ["min_us", v] ->
        case Integer.parse(v) do
          {n, ""} when n >= 0 -> is_integer(row["duration_us"]) and row["duration_us"] >= n
          _ -> false
        end

      [k, v] ->
        k in fields and String.downcase(to_string(row[k])) == v

      _ ->
        Enum.any?(fields, &String.contains?(String.downcase(to_string(row[&1])), term))
    end
  end

  def export(rows, :json), do: Jason.encode!(rows)

  def export(rows, :csv) do
    keys =
      if Enum.any?(rows, &Map.has_key?(&1, "created_at")),
        do:
          ~w(id worker queue created_at scheduled_at failed_at error_category retry_count workflow_id),
        else: ~w(id worker queue status duration_us at)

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
