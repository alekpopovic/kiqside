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
    assert body =~ "emails"
  end
end
