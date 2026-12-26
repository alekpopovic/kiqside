defmodule Kiqside.Web.Pages.Analytics do
  use Phoenix.Component

  def activity(rows, now) do
    today = div(now, 86400)
    counts = Enum.frequencies_by(rows, fn row -> div(String.to_integer(row["at"]), 3600) end)
    peak = Enum.max([1 | Map.values(counts)])

    for day <- (today - 6)..today do
      hours =
        for h <- 0..23 do
          n = Map.get(counts, day * 24 + h, 0)
          {h, n, if(n == 0, do: 0, else: ceil(4 * :math.sqrt(n / peak)))}
        end

      {Date.add(~D[1970-01-01], day), hours}
    end
  end

  def panel(assigns) do
    ~H"""
    <form :if={@view == "analytics"} phx-change="range">
      <label>
        History window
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
            {label}
          </option>
        </select>
      </label>
      <label>
        Queue
        <select name="analytics_queue">
          <option selected={@analytics_queue == ""} value="">All queues</option>
          <option
            :for={q <- Enum.sort(Enum.uniq([@analytics_queue | Enum.map(@history, & &1["queue"])]))}
            :if={q not in [nil, ""]}
            selected={q == @analytics_queue}
            value={q}
          >
            {q}
          </option>
        </select>
      </label>
    </form>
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
    <Kiqside.Web.Panels.overview :if={@view == "analytics"} rows={sample} snapshot={@snapshot} />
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
          Attempts in the latest 1,000 records · {length(sample)} this period · {previous} previous period
        </p>
      </div>
      <h2>Hourly activity · UTC</h2>
      <p>
        Seven days ending today, limited to the selected sample. Darker cells indicate more attempts.
      </p>
      <div class="heat-scroll">
        <table class="heat">
          <thead>
            <tr>
              <th scope="col">Day</th>
              <th :for={h <- 0..23} scope="col">{h}</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{date, hours} <- activity(sample, System.system_time(:second))}>
              <th scope="row">{Calendar.strftime(date, "%d %b")}</th>
              <td
                :for={{h, n, level} <- hours}
                title={"#{date} · #{h}:00 UTC · #{n} attempts"}
                data-level={level}
              >
                <span class="sr-only">{n} attempts</span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <h2>Recent duration · microseconds</h2>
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
