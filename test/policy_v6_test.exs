defmodule PolicyV6Test do
  use ExUnit.Case
  alias Kiqside.{Job, Processor}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "priority bands and explicit queue selection" do
    assert Job.new(Work, [], priority: 0).queue == "high"
    assert Job.new(Work, [], priority: 4).queue == "default"
    assert Job.new(Work, [], priority: 9).queue == "low"
    assert Job.new(Work, [], priority: 9, queue: :emails).queue == "emails"
    assert {:error, :invalid_job} = Job.build(Work, [], priority: 12)
    heads = for _ <- 1..60, do: hd(Processor.order(~w(high default low), 20))
    assert Enum.frequencies(heads) == %{"high" => 58, "default" => 1, "low" => 1}
  end
end
