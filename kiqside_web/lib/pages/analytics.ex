defmodule Kiqside.Web.Pages.Analytics do
  use Phoenix.Component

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
    </form>
    <% sample =
      if @range == "all",
        do: @history,
        else:
          Enum.filter(
            @history,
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
            @history,
            &(String.to_integer(&1["at"]) in (cutoff - String.to_integer(@range))..(cutoff - 1))
          ) %>
        <p>
          Attempts in the latest 1,000 records · {length(sample)} this period · {previous} previous period
        </p>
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
