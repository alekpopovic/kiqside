defmodule AdminTest do
  use ExUnit.Case

  test "bulk, scaling and tenant changes require authorization" do
    for {event, params} <- [
          {"bulk", %{"op" => "cancel", "ids" => "1 2"}},
          {"scale", %{"id" => "default", "target" => "1"}},
          {"tenant", %{"tenant" => "private"}}
        ] do
      assert {:noreply, s} =
               Kiqside.Web.handle_event(event, params, %Phoenix.LiveView.Socket{
                 assigns: %{__changed__: nil}
               })

      assert s.assigns.notice == "Access denied"
    end
  end

  test "CSV escapes formula prefixes and quotes" do
    assert Kiqside.Web.Panels.export([%{"id" => "=x\""}], :csv) =~ "'=x\"\""
  end
end
