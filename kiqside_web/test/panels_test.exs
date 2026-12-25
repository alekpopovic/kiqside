defmodule PanelsTest do
  use ExUnit.Case
  alias Kiqside.Web.Panels

  test "per queue sample" do
    assert [{"a", 1, 1, 13}] =
             Panels.performance([%{"queue" => "a", "duration_us" => 13, "status" => "dead"}])
  end
end
