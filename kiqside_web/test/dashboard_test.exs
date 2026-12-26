defmodule DashboardTest do
  use ExUnit.Case

  defp html(stats) do
    Kiqside.Web.render(%{stats: stats, __changed__: nil})
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  test "render status and handle outages" do
    assert html(nil) =~ "unavailable"

    body =
      html(%{
        active: 1,
        scheduled: 2,
        dead: 0,
        queues: [%{name: "emails", size: 4, paused: true}]
      })

    assert body =~ "Paused"
    assert body =~ "#ks .grid"
    refute body =~ "Phoenix.HTML.raw"
    assert body =~ "emails"
  end

  test "forged mutation events are denied by default" do
    assert {:noreply, socket} =
             Kiqside.Web.handle_event("pause", %{"id" => "default"}, %Phoenix.LiveView.Socket{
               assigns: %{__changed__: nil}
             })

    assert socket.assigns.notice == "Access denied"
  end
end
