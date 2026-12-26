defmodule BackendTest do
  alias Kiqside.Storage.Schema
  use ExUnit.Case
  alias Kiqside.Storage.ETS

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "ETS storage lifecycle" do
    start_supervised!(ETS)
    lifecycle(ETS)
  end

  test "Redis shares the storage contract" do
    Kiqside.Tenant.bind("contract-#{System.unique_integer()}")
    lifecycle(Kiqside.Storage.RedisBackend)
  end

  defp toggle(Kiqside.Storage.RedisBackend, value), do: Kiqside.Runtime.suspend(value)

  defp toggle(b, value) do
    {:ok, old} = b.metadata({:get, "controls"})
    assert {:ok, 1} = b.metadata({:put, "controls", old, Jason.encode!(%{suspended: value})})
  end

  defp lifecycle(b) do
    Application.put_env(:kiqside, :tenant_concurrency, %{Kiqside.Tenant.current() => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_concurrency) end)

    if b != Kiqside.Storage.RedisBackend do
      assert {:ok, 1} = b.metadata({:put, "a", nil, "1"})
      assert {:ok, 0} = b.metadata({:put, "a", nil, "2"})
      assert {:ok, "1"} = b.metadata({:get, "a"})
      assert {:ok, []} = b.active()
    end

    j = Kiqside.Job.new(Work, [])
    raw = Kiqside.Codec.encode!(j)
    row = {j, raw, "test-key-" <> j.id, 1}
    assert {:ok, 1} = b.enqueue([row])
    assert {:ok, 0} = b.enqueue([row])
    assert {:ok, ^j} = b.pending(j.id)
    assert {:ok, 1} = b.pause(:default)
    assert {:ok, %{queues: [%{head_age: age} | _]}} = b.stats()
    assert age >= 0
    assert {:ok, nil} = b.reserve(["default"])
    assert {:ok, 1} = b.resume(:default)
    toggle(b, true)
    assert {:ok, nil} = b.reserve(["default"])
    toggle(b, false)
    assert {:ok, t, ^raw} = b.reserve(["default"])
    assert {:ok, 1} = b.renew(t)
    extra = Kiqside.Job.new(Work, [], queue: :emails)
    assert {:ok, 1} = b.enqueue([{extra, Kiqside.Codec.encode!(extra), "unused", 0}])
    assert {:ok, nil} = b.reserve(["emails"])
    assert {:ok, 1} = b.cancel(extra.id)
    assert {:ok, 1} = b.finish(t, {:dead, raw}, 0)
    if b != Kiqside.Storage.RedisBackend, do: assert({:ok, [^raw]} = b.dead())
    assert {:ok, 0} = b.finish(t, :ok, 0)
    Application.put_env(:kiqside, :tenant_limits, %{Kiqside.Tenant.current() => 1})
    on_exit(fn -> Application.delete_env(:kiqside, :tenant_limits) end)
    blocker = Kiqside.Job.new(Work, [])
    assert {:ok, 1} = b.enqueue([{blocker, Kiqside.Codec.encode!(blocker), "unused", 0}])
    assert {:error, :overloaded} = b.retry_dead(j.id)
    assert {:ok, %{dead: 1, outstanding: 1}} = b.stats()
    assert {:ok, 1} = b.cancel(blocker.id)
    assert {:ok, 1} = b.retry_dead(j.id)
    Application.delete_env(:kiqside, :tenant_limits)
    assert {:ok, t, _} = b.reserve(["default"])
    assert {:ok, 1} = b.finish(t, {:schedule, %{j | scheduled_at: 1}}, 0)
    assert {:ok, 1} = b.promote()
    assert {:ok, 1} = b.cancel(j.id)
    assert {:ok, ["cancelled"]} = b.results([j.id])
    assert {:ok, [nil]} = Kiqside.Tenant.run("east", fn -> b.results([j.id]) end)
    assert {:ok, 0} = b.recover()
    assert {:ok, %{active: 0}} = b.stats()
    a = Kiqside.Job.new(Work, [])
    child = Kiqside.Job.new(Work, [], depends_on: [a.id])

    assert {:ok, 1} =
             b.enqueue(for job <- [a, child], do: {job, Kiqside.Codec.encode!(job), "unused", 0})

    assert {:ok, parent, _} = b.reserve(["default"])
    assert {:ok, nil} = b.reserve(["default"])
    assert {:ok, 1} = b.finish(parent, :ok, 0)
    assert {:ok, next, _} = b.reserve(["default"])
    assert {:ok, 1} = b.finish(next, :ok, 0)
    assert {:ok, [%{"status" => "ack"}]} = b.history(1)
    assert {:ok, [2, 1, 1]} = b.counts()
    reorder(b)
  end

  defp reorder(b) do
    [a, c] =
      for i <- 1..2 do
        j = Kiqside.Job.new(Work, [i])
        assert {:ok, 1} = b.enqueue([{j, Kiqside.Codec.encode!(j), "unused", 0}])
        j
      end

    move = if b == Kiqside.Storage.RedisBackend, do: Kiqside, else: b
    assert {:ok, 1} = move.move(c.id, "default", :front)
    assert {:ok, t, raw} = b.reserve(["default"])
    assert {:ok, ^c} = Kiqside.Job.decode(raw)
    assert {:ok, 0} = move.move(c.id, "emails", :back)
    assert {:ok, 1} = b.finish(t, :ok, 0)
    assert {:ok, 1} = move.move(a.id, "emails", :back)
    assert {:ok, %{queue: "emails"}} = b.pending(a.id)
    assert {:ok, 1} = b.cancel(a.id)
  end

  defmodule Repo do
    use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
  end

  if System.get_env("KIQ_TEST_PG") do
    test "PostgreSQL lifecycle and competing reservations" do
      alias Kiqside.Storage.Postgres
      start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), pool_size: 4, log: false})
      Application.put_env(:kiqside, :repo, Repo)
      on_exit(fn -> Application.delete_env(:kiqside, :repo) end)
      assert :ok = Schema.migrate(Repo)
      Repo.query!(Postgres.ddl())
      Application.put_env(:kiqside, Repo, url: System.fetch_env!("KIQ_TEST_PG"))
      on_exit(fn -> Application.delete_env(:kiqside, Repo) end)
      start_supervised!({Kiqside.Storage.Listener, repo: Repo})
      Registry.register(Kiqside.Wakeup, {nil, "default"}, nil)
      Process.sleep(100)
      lifecycle(Postgres)
      assert_receive :wake, 2000
      job = Kiqside.Job.new(Work, [])
      assert {:ok, 1} = Postgres.enqueue([{job, Kiqside.Codec.encode!(job), "unused", 0}])

      claims =
        1..10
        |> Task.async_stream(fn _ -> Postgres.reserve(["default"]) end)
        |> Enum.filter(&match?({:ok, {:ok, _, _}}, &1))

      assert [{:ok, {:ok, t, _}}] = claims
      assert {:ok, 1} = Postgres.finish(t, :ok, 0)
      assert {:ok, ["ack"]} = Postgres.results([job.id])

      rows =
        for i <- 1..3 do
          j = Kiqside.Job.new(Work, [i])
          {j, Kiqside.Codec.encode!(j), "unused", 0}
        end

      Application.delete_env(:kiqside, :tenant_concurrency)
      child = Kiqside.Job.new(Work, [], depends_on: Enum.map(rows, fn {j, _, _, _} -> j.id end))
      encoded = Kiqside.Codec.encode!(child)
      assert {:ok, 1} = Postgres.enqueue(rows ++ [{child, encoded, "unused", 0}])
      assert {:ok, claims} = Postgres.reserve_many(["default"], 10)
      assert Enum.map(claims, &List.last/1) == Enum.map(rows, &elem(&1, 1))
      acks = Enum.map(claims, fn [token, _] -> {token, 0} end)
      assert {:ok, [1, 1, 1, 0]} = Postgres.ack_many(acks ++ [hd(acks)])
      assert {:ok, [0, 0, 0]} = Postgres.ack_many(acks)
      assert {:ok, [[token, ^encoded]]} = Postgres.reserve_many(["default"], 10)
      assert {:ok, 1} = Postgres.finish(token, :ok, 0)
    end
  end
end

defmodule StorePropertyTest do
  use ExUnit.Case
  use ExUnitProperties
  alias Kiqside.Storage.{ETS, Postgres, RedisBackend}

  defmodule Repo do
    use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
  end

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  setup do
    start_supervised!(ETS)

    if url = System.get_env("KIQ_TEST_PG") do
      start_supervised!({Repo, url: url, log: false, pool_size: 2})
      Application.put_env(:kiqside, :repo, Repo)
      on_exit(fn -> Application.delete_env(:kiqside, :repo) end)
      Repo.query!(Postgres.ddl())
      {:ok, backends: [RedisBackend, ETS, Postgres]}
    else
      {:ok, backends: [RedisBackend, ETS]}
    end
  end

  property "all stores agree on FIFO, cancellation, acknowledgement and stale tokens", %{
    backends: backends
  } do
    check all(flags <- list_of(boolean(), min_length: 1, max_length: 9), max_runs: 15) do
      jobs = for i <- 1..length(flags), do: Kiqside.Job.new(Work, [i])
      Kiqside.Tenant.bind("property-#{System.unique_integer([:positive])}")

      for b <- backends do
        assert {:ok, 1} = b.enqueue(for j <- jobs, do: {j, Kiqside.Codec.encode!(j), "unused", 0})
        for {j, true} <- Enum.zip(jobs, flags), do: assert({:ok, 1} = b.cancel(j.id))

        for {j, false} <- Enum.zip(jobs, flags) do
          assert {:ok, token, raw} = b.reserve(["default"])
          assert {:ok, ^j} = Kiqside.Job.decode(raw)
          assert {:ok, 1} = b.finish(token, :ok, 1)
          assert {:ok, 0} = b.finish(token, :ok, 1)
        end

        assert {:ok, nil} = b.reserve(["default"])
        expected = Enum.map(flags, &if(&1, do: "cancelled", else: "ack"))
        assert {:ok, ^expected} = b.results(Enum.map(jobs, & &1.id))
      end
    end
  end
end
