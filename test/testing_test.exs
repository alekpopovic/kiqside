defmodule TestingTest do
  use ExUnit.Case, async: true
  use Kiqside.Testing, mode: :manual

  defmodule Sample do
    use Kiqside.Worker

    def perform([x]),
      do:
        (
          send(self(), {:seen, x})
          :ok
        )
  end

  test "manual submissions and assertions are process local" do
    Sample.enqueue([1])
    assert_enqueued(worker: Sample, args: [1])
    assert :ok = perform_job(Sample)
    assert_received {:seen, 1}
    refute_enqueued(worker: Sample)
    Sample.enqueue_bulk([[1], [2]])
    assert [:ok, :ok] = drain_queue(:default)
    Sample.enqueue_in([2], 5)
    clear_all()
    assert [] == all_enqueued()
    mode(:disabled)
    Sample.enqueue([3])
    refute_received {:seen, 3}
  end

  test "inline exercises JSON and returns immediately" do
    mode(:inline)
    Sample.enqueue([%{id: 3}])
    assert_received {:seen, %{"id" => 3}}
    assert [] == all_enqueued()
  end

  test "manual dependencies use only case-local results" do
    {:ok, _} = Kiqside.enqueue_batch(Sample, [[1]], {Sample, [2]})
    assert [:ok, :ok] = drain_queue(:default)
    assert_received {:seen, 2}
  end

  test "inline honors success, failure and completion conditions" do
    mode(:inline)

    assert {:ok, _} =
             Kiqside.enqueue_batch(Sample, [[1]], failure: {Sample, [2]}, complete: {Sample, [3]})

    refute_received {:seen, 2}
    assert_received {:seen, 3}
    assert {:error, _} = Kiqside.enqueue_batch(Sample, [[]], failure: {Sample, [4]})
    assert_received {:seen, 4}
  end
end
