defmodule CrashRepo do
  use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
end

defmodule CrashWorker do
  use Kiqside.Worker
  def perform(_), do: :ok
end

alias Kiqside.Storage.Postgres
{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
Application.put_env(:kiqside, :repo, CrashRepo)
Application.put_env(:kiqside, :namespace, "crash-test")
{:ok, _} = CrashRepo.start_link(url: System.fetch_env!("KIQ_TEST_PG"), log: false)

case System.argv() do
  ["enqueue"] ->
    :ok = Kiqside.Storage.Schema.migrate(CrashRepo)
    j = Kiqside.Job.new(CrashWorker, ["before crash"])
    {:ok, 1} = Postgres.enqueue([{j, Kiqside.Codec.encode!(j), "unused", 0}])
    {:ok, _, _} = Postgres.reserve(["default"])

  ["recover"] ->
    [[lease]] = CrashRepo.query!("SELECT lease FROM kiqside_jobs WHERE state='active'").rows

    true =
      Enum.any?(1..40, fn _ ->
        Process.sleep(500)
        Postgres.recover() == {:ok, 1}
      end)

    {:ok, 0} = Postgres.finish(lease, :ok, 0)
    {:ok, token, raw} = Postgres.reserve(["default"])
    {:ok, %{args: ["before crash"]}} = Kiqside.Job.decode(raw)
    {:ok, 1} = Postgres.finish(token, :ok, 0)
    {:ok, nil} = Postgres.reserve(["default"])
    IO.puts("PostgreSQL replayed committed work and rejected the stale lease")
end
