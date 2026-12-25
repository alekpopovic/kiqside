defmodule InsightsTest do
  use ExUnit.Case
  alias Kiqside.Insights

  test "percentiles and bounded audit stream" do
    assert %{percentiles: %{95 => 95}, throughput: [{"1", 100}]} =
             Insights.summarize(for i <- 1..100, do: %{"at" => "1", "duration_us" => i})

    assert {:ok, "OK"} = Insights.audit("retry", "x", "ok", "test")
    assert %{redis_bytes: n, audit: [%{"actor" => "test"} | _]} = Insights.snapshot()
    assert is_integer(n)
  end

  test "alerts clear on recovery" do
    Application.put_env(:kiqside, :alert_depth, 10)
    on_exit(fn -> Application.delete_env(:kiqside, :alert_depth) end)
    assert MapSet.new(["a"]) == Kiqside.Policy.tick([%{name: "a", size: 10}], MapSet.new())
    assert MapSet.new() == Kiqside.Policy.tick([%{name: "a", size: 0}], MapSet.new(["a"]))
  end
end
