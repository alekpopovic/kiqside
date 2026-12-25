defmodule HooksTest do
  use ExUnit.Case

  defmodule Work do
    use Kiqside.Worker
    def before_perform(_), do: {:discard, :blocked}
    def perform(_), do: :ok
    def after_perform(_, result), do: send(self(), result)
  end

  test "before can veto and after sees the outcome" do
    assert {:discard, :blocked} = Kiqside.Executor.run(Kiqside.Job.new(Work, []))
    assert_received {:discard, :blocked}
  end

  test "duplicate successful deliveries skip repeated effects" do
    job = Kiqside.Job.new(Work, [])
    assert :ok = Kiqside.Idempotency.call(job, fn _ -> :ok end)
    assert :ok = Kiqside.Idempotency.call(job, fn _ -> flunk() end)
  end
end
