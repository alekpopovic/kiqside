defmodule PanelsTest do
  use ExUnit.Case
  alias Kiqside.Web.Panels

  test "live graph layers a join after both inputs" do
    steps =
      for name <- ~w(a b c),
          do: %{
            "name" => name,
            "id" => name,
            "depends_on" => if(name == "c", do: ~w(a b), else: [])
          }

    %{nodes: [a, b, c]} = Kiqside.Web.Dependencies.layout(steps)
    assert a.y != b.y and a.x == b.x
    assert c.x > a.x and length(c.parents) == 2
  end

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

defmodule ActivityTest do
  use ExUnit.Case

  test "hourly activity spans UTC day boundaries" do
    rows = for t <- [86399, 86400, 86400], do: %{"at" => to_string(t)}
    days = Kiqside.Web.Pages.Analytics.activity(rows, 86400)
    assert length(days) == 7
    assert [{~D[1970-01-01], first}, {~D[1970-01-02], last}] = Enum.take(days, -2)
    assert List.last(first) == {23, 1, 3}
    assert hd(last) == {0, 2, 4}
  end
end

defmodule TrendTest do
  use ExUnit.Case
  alias Kiqside.Web.Pages.Analytics

  test "recorded bars are dense and use UTC boundaries" do
    rows = [%{hour: 23, attempts: 1250, dead: 5}, %{hour: 24, attempts: 1, dead: 0}]
    assert [%{total: 1250}, %{total: 1}] = Enum.take(Analytics.buckets(rows, 90, 86400), -2)

    assert [%{coverage: "missing"}, %{coverage: "observed", total: 0}] =
             Enum.take(
               Analytics.buckets([%{hour: 24, attempts: 0, dead: 0, minutes: 1}], 1, 86400),
               -2
             )

    assert length(Analytics.buckets(rows, 1, 86400)) == 24
  end
end
