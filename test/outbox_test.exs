defmodule OutboxTest do
  use ExUnit.Case
  alias Ecto.Multi
  alias Kiqside.Outbox

  defmodule Repo do
    use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
  end

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  if !System.get_env("KIQ_TEST_PG"), do: @moduletag(skip: "Set KIQ_TEST_PG to a test database")

  test "rollback removes submission, committed delivery survives Redis retry" do
    start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), pool_size: 2, log: false})
    assert :ok = Outbox.upgrade(Repo)
    assert [[true]] = Repo.query!("SELECT to_regclass('kiqside_outbox_ready') IS NOT NULL").rows

    Repo.query!(
      "INSERT INTO kiqside_outbox(namespace,payload,published_at) VALUES ($1,$2,now()-make_interval(days => 2))",
      [Kiqside.Config.key(""), "old"]
    )

    assert {:ok, 1} = Outbox.prune(Repo, 86_400)
    multi = Outbox.add(Multi.new(), :job, Work, [], queue: :emails)
    assert {:error, :stop, :failed, _} = Repo.transaction(Multi.error(multi, :stop, :failed))
    assert {:ok, 0} = Outbox.flush(Repo)
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    assert {:ok, %{job: job}} = Repo.transaction(multi)
    assert {:error, :not_found} = Kiqside.pending(job.id)

    [[seq]] =
      Repo.query!("INSERT INTO kiqside_outbox(namespace,payload) VALUES ($1,$2) RETURNING seq", [
        Kiqside.Config.key(""),
        "bad"
      ]).rows

    assert {:ok, 1} = Outbox.flush(Repo)

    assert [[1, "invalid_job", true]] =
             Repo.query!(
               "SELECT attempts,last_error,failed_at IS NOT NULL FROM kiqside_outbox WHERE seq=$1",
               [seq]
             ).rows

    assert {:ok, [[^seq, 1, "invalid_job", true]]} = Outbox.list(Repo)
    assert {:ok, 0} = Kiqside.Tenant.run("east", fn -> Outbox.retry(Repo, seq) end)
    assert {:ok, 1} = Outbox.retry(Repo, seq)
    assert :ok = Kiqside.Client.publish_outbox(job)
    assert {:ok, 1} = Kiqside.cancel(job.id)
    assert {:ok, 0} = Outbox.flush(Repo)
  end

  test "supervised publisher flushes committed jobs" do
    start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), pool_size: 2, log: false})
    Outbox.upgrade(Repo)
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    {:ok, %{job: job}} = Repo.transaction(Outbox.add(Multi.new(), :job, Work, [], queue: :emails))
    start_supervised!({Outbox.Publisher, repo: Repo, interval: 20})

    assert Enum.any?(1..50, fn _ ->
             Process.sleep(20)
             match?({:ok, _}, Kiqside.pending(job.id))
           end)

    assert {:ok, 1} = Kiqside.cancel(job.id)
  end
end
