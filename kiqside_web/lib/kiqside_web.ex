defmodule Kiqside.Web do
  @moduledoc "Read-only LiveView dashboard. Mount inside your authenticated admin live_session."
  use Phoenix.LiveView

  @impl true
  def mount(_, _, socket), do: {:ok, refresh(socket)}
  @impl true
  def handle_info(:refresh, socket), do: {:noreply, refresh(socket)}

  defp refresh(socket) do
    stats =
      case Kiqside.stats() do
        {:ok, data} -> data
        {:error, _} -> nil
      end

    if connected?(socket), do: Process.send_after(self(), :refresh, 2000)
    assign(socket, :stats, stats)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <section
      id="kiqside"
      style="font:16px/1.6 system-ui;color:#162e3c;background:#f3f7fa;padding:clamp(16px,4vw,60px);border-radius:18px"
    >
      <header style="display:flex;align-items:baseline;justify-content:space-between;flex-wrap:wrap">
        <h1 style="font-size:28px;font-weight:700">Kiqside</h1>
        <small>Refreshes every 2 seconds</small>
      </header>
      <p :if={!@stats} role="alert">Queue statistics unavailable. Retrying…</p>
      <div :if={@stats}>
        <dl style="display:flex;gap:14px;flex-wrap:wrap;margin:24px 0">
          <div
            :for={
              {label, value} <- [
                {"Running", @stats.active},
                {"Scheduled", @stats.scheduled},
                {"Dead", @stats.dead}
              ]
            }
            style="flex:1;min-width:105px;background:white;border-radius:12px;padding:16px"
          >
            <dt>{label}</dt>
            <dd style="font-weight:700;font-size:28px;margin:0">{value}</dd>
          </div>
        </dl>
        <table style="width:100%;text-align:left;border-spacing:0 10px;border-collapse:separate">
          <thead>
            <tr>
              <th>Queue</th>
              <th>Status</th>
              <th style="text-align:right">Pending</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={q <- @stats.queues}>
              <td>{q.name}</td>
              <td style={if q.paused, do: "color:#9a470a", else: "color:#076548"}>
                {if q.paused, do: "Paused", else: "Open"}
              </td>
              <td style="text-align:right;font-variant-numeric:tabular-nums">{q.size}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
    """
  end
end
