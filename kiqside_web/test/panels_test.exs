defmodule PanelsTest do
  use ExUnit.Case
  alias Kiqside.Web.Panels

  test "slowest workers use P95 and count failures" do
    assert [{"slow", 100, 1}, {"fast", 1, 0}] =
             Panels.slowest([
               %{"worker" => "fast", "duration_us" => 1},
               %{"worker" => "slow", "duration_us" => 100, "status" => "dead"}
             ])
  end

  test "per queue sample" do
    assert [{"a", 1, 1, 13}] =
             Panels.performance([%{"queue" => "a", "duration_us" => 13, "status" => "dead"}])
  end

  test "combine exact fields with case insensitive worker search" do
    row = %{"attempt" => 3, "worker" => "App.Mail", "queue" => "a"}
    assert [^row] = Panels.filter([row], "queue:a mail attempt:3")
    assert [] = Panels.filter([row], "queue:b")
  end

  test "detect repeated acknowledgements and filter by latency" do
    row = %{"id" => "a", "status" => "ack", "duration_us" => 1200}
    assert [{"a", 2}] = Panels.duplicates([row, row, %{row | "status" => "dead"}])
    assert [^row] = Panels.filter([row], "min_us:1100")
    assert [] = Panels.filter([row], "min_us:1300")
  end
end
