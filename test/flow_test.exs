defmodule FlowTest do
  use ExUnit.Case
  alias Kiqside.Flow

  defmodule Work do
    use Kiqside.Worker
    def perform(values), do: {:ok, Enum.sum(values)}
  end

  defp done(id) do
    Enum.any?(1..200, fn _ ->
      Process.sleep(15)
      {:ok, f} = Flow.status(id)
      Enum.all?(f["steps"], &(&1["status"] == "ack"))
    end)
  end

  test "persistent definition and status without arguments" do
    assert {:ok, %{"id" => id, "version" => 1}} = Flow.start([{"sum", Work, [2], []}])
    assert done(id)
    assert {:ok, %{"steps" => [%{"raw" => _}]}} = Flow.get(id)
    assert {:ok, %{"steps" => [step]}} = Flow.status(id)
    refute Map.has_key?(step, "raw")
    assert {:error, :not_found} = Kiqside.Tenant.run("west", fn -> Flow.get(id) end)
  end

  test "failed admission leaves no definition or index entry" do
    Kiqside.Tenant.bind("atomic")
    Application.put_env(:kiqside, :tenant_limits, %{"atomic" => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_limits) end)

    assert {:error, {:submission, id, :overloaded}} =
             Flow.start([{"x", Work, [], []}, {"y", Work, [], []}])

    assert {:error, :not_found} = Flow.get(id)
    assert {:ok, []} = Flow.list()
  end

  test "concurrent writers do not lose recent workflows" do
    ids =
      1..10
      |> Task.async_stream(fn n -> Flow.start([{"x", Work, [n], []}]) end, max_concurrency: 5)
      |> Enum.map(fn {:ok, {:ok, %{"id" => id}}} -> id end)

    {:ok, all} = Flow.list()
    assert ids -- all == []
  end

  test "repeating a request returns the same workflow" do
    steps = [{"a", Work, [1], []}]
    {:ok, ref} = Flow.start(steps, "order-1")
    assert {:ok, ^ref} = Flow.start(steps, "order-1")
    assert {:error, :request_mismatch} = Flow.start([{"a", Work, [2], []}], "order-1")
  end

  test "archival preserves terminal status and discards encoded arguments" do
    {:ok, %{"id" => id}} = Flow.start([{"a", Work, [17], []}])
    assert done(id)
    assert :ok = Kiqside.Archiver.check(id)
    assert :ok = Kiqside.Archiver.archive(id)
    assert {:ok, %{"state" => "archived", "steps" => [s]}} = Flow.status(id)
    refute Map.has_key?(s, "raw")
    assert {:error, :archived} = Flow.replay(id, "a")
    assert {:error, :archived} = Flow.resume(id)
    assert {:ok, []} = Flow.history(id)
  end

  test "named events and manual approvals are durable gates" do
    {:ok, %{"id" => id}} = Flow.start([{"a", Work, [1], [await: "approve:invoice"]}])
    assert {:snooze, 1} = Flow.gate(id, "approve:invoice")
    assert {:error, :unknown_signal} = Flow.signal(id, "other")
    assert :ok = Flow.approve(id, "invoice")
    assert done(id)
  end

  test "pause defers pending work across processor restarts" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    {:ok, %{"id" => id}} = Flow.start([{"x", Work, [1], [queue: :emails]}])
    {:ok, _} = Flow.pause(id)
    assert {:snooze, 1} = Flow.gate(id)
    assert {:ok, [%{"event" => "paused"} | _]} = Flow.history(id)
    {:ok, _} = Flow.resume(id)
    Kiqside.resume(:emails)
    assert done(id)
  end

  test "append checks definition version and can join another workflow" do
    {:ok, %{"id" => first}} = Flow.start([{"a", Work, [5], []}])
    assert done(first)
    {:ok, a} = Flow.step_id(first, "a")
    {:ok, %{"id" => id}} = Flow.start([{"b", Work, [6], []}])
    steps = [{"sum", Work, [], [after: ["b"], requires: [a], pass_results: true]}]
    assert {:error, :conflict} = Flow.append(id, 0, steps)
    assert {:ok, %{"version" => 2}} = Flow.append(id, 1, steps)
    assert done(id)
    {:ok, j} = Flow.step_id(id, "sum")
    assert {:ok, 11} = Kiqside.result(j)
  end

  test "result conditions select a branch" do
    {:ok, %{"id" => id}} =
      Flow.start([
        {"a", Work, [3], []},
        {"yes", Work, [4], [after: ["a"], match_result: 3]},
        {"no", Work, [5], [after: ["a"], match_result: 2]}
      ])

    assert done(id)
    {:ok, y} = Flow.step_id(id, "yes")
    {:ok, n} = Flow.step_id(id, "no")
    assert {:ok, 4} = Kiqside.result(y)
    assert {:error, :not_found} = Kiqside.result(n)
  end

  test "replay forks only downstream steps" do
    {:ok, %{"id" => id}} =
      Flow.start([
        {"a", Work, [3], []},
        {"b", Work, [4], [after: ["a"], pass_results: true]},
        {"c", Work, [2], [after: ["b"], pass_results: true]}
      ])

    assert done(id)
    {:ok, %{"id" => fork}} = Flow.replay(id, "b")
    assert done(fork)
    assert {:error, :unknown_step} = Flow.step_id(fork, "a")
    {:ok, c} = Flow.step_id(fork, "c")
    assert {:ok, 9} = Kiqside.result(c)
  end
end

defmodule TemplateTest do
  use ExUnit.Case
  alias Kiqside.{Flow, Template}
  @behaviour Template
  defmodule Sum do
    use Kiqside.Worker
    def perform(args), do: {:ok, Enum.sum(args)}
  end

  @impl true
  def steps(1, %{rows: rows}), do: Template.parallel(Sum, rows, Sum)

  test "append a parallel stage and its join as one version" do
    {:ok, %{"id" => id}} = Flow.start([{"root", Sum, [], []}])
    assert {:error, :invalid_stage} = Template.expand_join(id, 1, "root", "empty", Sum, [], Sum)

    assert {:ok, %{"version" => 2}} =
             Template.expand_join(id, 1, "root", "total", Sum, [[4], [7]], Sum)

    assert {:error, :conflict} = Template.expand_join(id, 1, "root", "other", Sum, [[1]], Sum)
    assert {:error, :unknown_step} = Flow.step_id(id, "other-0")
    {:ok, last} = Flow.step_id(id, "total")

    assert Enum.any?(1..150, fn _ ->
             Process.sleep(20)
             Kiqside.result(last) == {:ok, 11}
           end)
  end

  test "parallel template joins all outputs and accepts new branches" do
    {:ok, %{"id" => id}} = Template.start(__MODULE__, 1, %{rows: [[1], [2]]}, "first")
    assert {:ok, _} = Template.expand(id, 1, "join", [{"next", Sum, [1], [pass_results: true]}])
    {:ok, child} = Flow.step_id(id, "next")

    assert Enum.any?(1..150, fn _ ->
             Process.sleep(20)
             Kiqside.result(child) == {:ok, 4}
           end)
  end
end

defmodule CheckpointTest do
  use ExUnit.Case
  alias Kiqside.Checkpoint

  defmodule Cursor do
    use Kiqside.Worker

    def perform([]) do
      case Checkpoint.read() do
        {:error, :not_found} ->
          :ok = Checkpoint.save(42)
          {:snooze, 0}

        {:ok, n} ->
          {:ok, n}
      end
    end
  end

  test "a new reservation continues from the persisted cursor" do
    assert {:error, :outside_worker} = Checkpoint.save(0)
    {:ok, job} = Cursor.enqueue([])

    assert Enum.any?(1..150, fn _ ->
             Process.sleep(20)
             Kiqside.result(job.id) == {:ok, 42}
           end)
  end
end
