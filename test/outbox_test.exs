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

    assert :ok = Kiqside.Client.publish_outbox(job)
    assert {:ok, 1} = Kiqside.cancel(job.id)
    assert {:ok, 0} = Outbox.flush(Repo)
  end
end
