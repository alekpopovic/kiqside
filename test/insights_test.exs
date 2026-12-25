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
end
