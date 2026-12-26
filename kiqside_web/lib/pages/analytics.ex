defmodule Kiqside.Web.Pages.Analytics do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def activity(rows, now) do
    today = div(now, 86400)
    counts = Enum.frequencies_by(rows, fn row -> div(String.to_integer(row["at"]), 3600) end)
    grid(counts, today)
  end

  defp grid(counts, today, empty \\ 0) do
    peak = Enum.max([1 | Map.values(counts)])

    for day <- (today - 6)..today do
      hours =
        for h <- 0..23 do
          n = Map.get(counts, day * 24 + h, empty)
          {h, n, if(n in [nil, 0], do: 0, else: ceil(4 * :math.sqrt(n / peak)))}
        end

      {Date.add(~D[1970-01-01], day), hours}
    end
  end

  def buckets(rows, days, now) do
    step = if days == 1, do: 1, else: 24
    last = div(now, 3600 * step)
    data = Enum.group_by(rows, &div(&1.hour, step))

    for key <- (last - div(days * 24, step) + 1)..last do
      group = Map.get(data, key, [])
      minutes = Enum.sum(Enum.map(group, &Map.get(&1, :minutes, 0)))
      expected = min(step * 60, div(now, 60) - key * step * 60 + 1)
      time = DateTime.from_unix!(key * step * 3600)

      %{
        time: Calendar.strftime(time, if(step == 1, do: "%Y-%m-%d %H:00", else: "%Y-%m-%d")),
        coverage:
          cond do
            group == [] -> "missing"
            minutes < expected -> "partial"
            true -> "observed"
          end,
        total: Enum.sum(Enum.map(group, & &1.attempts)),
        dead: Enum.sum(Enum.map(group, & &1.dead))
      }
    end
  end

  defp download(rows, :csv),
    do:
      "utc,coverage,attempts,dead\n" <>
        Enum.map_join(
          rows,
          "\n",
          &"#{&1.time},#{&1.coverage},#{display(&1, &1.total)},#{display(&1, &1.dead)}"
        )

  defp download(rows, :json), do: Jason.encode!(rows)

  defp display(%{coverage: "missing"}, _), do: ""
  defp display(_, n), do: n

  defp description(bar),
    do:
      "#{bar.time} UTC · #{bar.coverage}" <>
        if(bar.coverage == "missing", do: "", else: " · #{bar.total} attempts · #{bar.dead} dead")

  defp trend(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")
    bars = buckets(assigns.rows, assigns.days, System.system_time(:second))

    assigns =
      assign(assigns,
        bars: bars,
        peak: Enum.max([1 | Enum.map(bars, & &1.total)]),
        total: Enum.sum(Enum.map(bars, & &1.total)),
        dead: Enum.sum(Enum.map(bars, & &1.dead))
      )

    ~H"""
    <section id="activity-trend">
      <h2>{t(@locale, "Recorded activity · UTC")}</h2>
      <form phx-change="days">
        <label>
          {t(@locale, "Period")}
          <select name="days">
            <option :for={day <- [1, 7, 30, 90]} selected={@days == day} value={day}>
              {if day == 1, do: t(@locale, "24 hours"), else: "#{day} #{t(@locale, "calendar days")}"}
            </option>
          </select>
        </label>
        <a
          :for={fmt <- [:csv, :json]}
          download={"activity.#{fmt}"}
          href={"data:text/plain;base64,"<>Base.encode64(download(@bars,fmt))}
        >
          {t(@locale, "Export")} {fmt}
        </a>
        <button type="button" id="print-analytics">{t(@locale, "Print / PDF")}</button>
      </form>
      <strong>{@total} {t(@locale, "attempts ·")} {@dead} {t(@locale, "terminal failures")}</strong>
      <p>
        {t(
          @locale,
          "Worker observations since collection started. Hatched bars lack reports. Partial periods have gaps in worker heartbeats."
        )}
      </p>
      <div class="trend-scroll">
        <div class="trend-bars" style={"min-width:#{length(@bars)*10}px"}>
          <button
            :for={bar <- @bars}
            type="button"
            style={"height:#{max(2,100*bar.total/@peak)}%"}
            data-coverage={bar.coverage}
            data-value={description(bar)}
            aria-label={description(bar)}
          >
          </button>
        </div>
      </div>
      <p role="status" id="bar-info" phx-update="ignore">
        {t(@locale, "Focus or tap a bar for details")}
      </p>
      <details>
        <summary>{t(@locale, "Show data table")}</summary>
        <table>
          <thead>
            <tr>
              <th>UTC</th>
              <th>{t(@locale, "Coverage")}</th>
              <th>{t(@locale, "Attempts")}</th>
              <th>{t(@locale, "Dead")}</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={bar <- @bars}>
              <th scope="row">{bar.time}</th>
              <td>{t(@locale, bar.coverage)}</td>
              <td>{display(bar, bar.total)}</td>
              <td>{display(bar, bar.dead)}</td>
            </tr>
          </tbody>
        </table>
      </details>
    </section>
    """
  end

  defp heat(rows, _) when is_list(rows) do
    today = div(System.system_time(:second), 86400)
    counts = for r <- rows, div(r.hour, 24) >= today - 6, into: %{}, do: {r.hour, r.attempts}
    grid(counts, today, nil)
  end

  defp heat(_, sample), do: activity(sample, System.system_time(:second))

  def panel(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <form :if={@view == "analytics"} phx-change="range">
      <label>
        {t(@locale, "Recent attempts window")}
        <select name="range">
          <option
            :for={
              {n, label} <- [
                {"all", "Last 1,000 attempts"},
                {"300", "5 minutes"},
                {"3600", "1 hour"},
                {"86400", "24 hours"}
              ]
            }
            selected={@range == n}
            value={n}
          >
            {t(@locale, label)}
          </option>
        </select>
      </label>
      <label>
        {t(@locale, "Queue")}
        <select name="analytics_queue">
          <option selected={@analytics_queue == ""} value="">{t(@locale, "All queues")}</option>
          <option
            :for={
              q <-
                Enum.sort(
                  Enum.uniq([@analytics_queue | @queue_names ++ Enum.map(@history, & &1["queue"])])
                )
            }
            :if={q not in [nil, ""]}
            selected={q == @analytics_queue}
            value={q}
          >
            {q}
          </option>
        </select>
      </label>
    </form>
    <.trend :if={is_list(@recorded)} locale={@locale} days={@days} rows={@recorded} />
    <p :if={@recorded == :unavailable} role="alert">
      {t(@locale, "Recorded activity unavailable. Showing recent attempts.")}
    </p>
    <% scoped = Enum.filter(@history, &(@analytics_queue == "" or &1["queue"] == @analytics_queue)) %>
    <% sample =
      if @range == "all",
        do: scoped,
        else:
          Enum.filter(
            scoped,
            &(String.to_integer(&1["at"]) >=
                System.system_time(:second) - String.to_integer(@range))
          ) %>
    <Kiqside.Web.Panels.overview
      :if={@view == "analytics"}
      locale={@locale}
      rows={sample}
      snapshot={@snapshot}
    />
    <pre :if={@view == "analytics" and @detail != nil}>{inspect(@detail,pretty: true)}</pre>
    <section :if={@view == "analytics"}>
      <div :if={@range != "all"}>
        <% cutoff = System.system_time(:second) - String.to_integer(@range) %>
        <% previous =
          Enum.count(
            scoped,
            &(String.to_integer(&1["at"]) in (cutoff - String.to_integer(@range))..(cutoff - 1))
          ) %>
        <p>
          {t(@locale, "Attempts in the latest 1,000 records ·")} {length(sample)} {t(
            @locale,
            "this period ·"
          )} {previous} {t(@locale, "previous period")}
        </p>
      </div>
      <h2>{t(@locale, "Hourly activity · UTC")}</h2>
      <p>
        {if is_list(@recorded),
          do: t(@locale, "Most recent seven days within the selected period."),
          else: t(@locale, "Limited to the selected sample.")} {t(
          @locale,
          "Darker cells indicate more attempts."
        )}
      </p>
      <div class="heat-scroll">
        <table class="heat">
          <thead>
            <tr>
              <th scope="col">{t(@locale, "Day")}</th>
              <th :for={h <- 0..23} scope="col">{h}</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{date, hours} <- heat(@recorded, sample)}>
              <th scope="row">{Calendar.strftime(date, "%d %b")}</th>
              <td
                :for={{h, n, level} <- hours}
                title={"#{date} · #{h}:00 UTC · " <> if(is_nil(n),do: t(@locale, "No report"),else: "#{n} #{t(@locale, "attempts")}")}
                data-level={level}
                data-coverage={if is_nil(n), do: "missing"}
              >
                <span class="sr-only">
                  {if is_nil(n), do: t(@locale, "No report"), else: "#{n} #{t(@locale, "attempts")}"}
                </span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <h2>{t(@locale, "Recent duration · microseconds")}</h2>
      <div class="chart">
        <% peak = Enum.max([1 | Enum.map(Enum.take(sample, 60), & &1["duration_us"])]) %>
        <i
          :for={r <- Enum.reverse(Enum.take(sample, 60))}
          title={"#{r["id"]} · #{r["duration_us"]} μs"}
          style={"height:#{100*r["duration_us"]/peak}%"}
        >
        </i>
      </div>
    </section>
    """
  end
end
