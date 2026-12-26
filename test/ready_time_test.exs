defmodule ReadyTimeTest do
  use ExUnit.Case
  alias Kiqside.{Queues, Config, Job}
  alias Kiqside.Storage.Adapter

  test "delay is excluded in Redis and portable age calculations" do
    now = System.system_time(:second)

    raw =
      Jason.encode!(%{
        created_at: now - 900,
        enqueued_ms: (now - 890) * 1000,
        scheduled_at: now - 4
      })

    assert Queues.age(raw) in 4..6
    assert Queues.age(~s({"created_at":#{now - 30}})) in 30..32
    assert Queues.ready_ms(now, nil, now + 1.25) == now * 1000 + 1250
    key = Config.key("queue:emails")
    Kiqside.pause(:emails)

    on_exit(fn ->
      Adapter.command(["LREM", key, 1, raw])
      Kiqside.resume(:emails)
    end)

    {:ok, _} = Adapter.command(["RPUSH", key, raw])
    {:ok, stats} = Kiqside.stats()
    assert Enum.find(stats.queues, &(&1.name == "emails")).head_age in 4..6
  end

  test "a manual replay resets the wait clock and previous failure" do
    job = %{Job.new(__MODULE__, []) | enqueued_ms: 1, error_category: "timeout", retry_count: 1}
    assert %{error_category: nil, retry_count: 0, enqueued_ms: ms} = Queues.replay(job)
    assert ms > 1
  end
end
