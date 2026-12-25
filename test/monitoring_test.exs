defmodule MonitoringTest do
  use ExUnit.Case

  test "local readiness requires Redis and processors" do
    assert {:ok, %{processors: 3, redis: :up}} = Kiqside.health()
  end
end
