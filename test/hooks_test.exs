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
end
