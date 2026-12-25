defmodule PanelsTest do
  use ExUnit.Case
  alias Kiqside.Web.Panels

  test "per queue sample" do
    assert [{"a", 1, 1, 13}] =
             Panels.performance([%{"queue" => "a", "duration_us" => 13, "status" => "dead"}])
  end

  test "combine exact fields with case insensitive worker search" do
    row = %{"attempt" => 3, "worker" => "App.Mail", "queue" => "a"}
    assert [^row] = Panels.filter([row], "queue:a mail attempt:3")
    assert [] = Panels.filter([row], "queue:b")
  end
end
