defmodule NavigationTest do
  use ExUnit.Case
  alias Kiqside.Web

  test "deep links preserve the host mount and draft, with a safe fallback" do
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: nil, draft: [:step]}}

    for view <-
          ~w(overview queues history workflows analytics nodes failed jobs scheduled workers alerts logs unknown) do
      {:noreply, next} = Web.handle_params(%{"view" => view}, "https://host/ops", socket)
      expected = if view == "unknown", do: "overview", else: view
      assert next.assigns.view == expected
      assert next.assigns.draft == [:step]

      html =
        next.assigns
        |> Map.merge(%{__changed__: nil, stats: %{active: 0, scheduled: 0, dead: 0, queues: []}})
        |> Web.render()
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

      assert html =~ "/ops?view=#{expected}"
      assert length(Regex.scan(~r/aria-current="page"/, html)) == 1
      assert html =~ "Live job history" == (view == "history")
    end
  end

  test "changing language preserves action values and queue names" do
    for {locale, label} <- [{"sr", "Podešavanja reda"}, {"hr", "Postavke reda"}] do
      html =
        Web.render(%{
          __changed__: nil,
          locale: locale,
          view: "queues",
          controls: ["retry", "cancel", "scale", "create_queue"],
          admin: true,
          stats: %{
            active: 0,
            scheduled: 0,
            dead: 0,
            queues: [%{name: "Running", size: 0, paused: false}]
          }
        })
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

      assert html =~ label
      assert html =~ "Running"
      assert html =~ ~s(value="retry">ponovi)
    end
  end
end
