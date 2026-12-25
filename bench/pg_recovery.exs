defmodule RecoveryRepo do
  use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
end

alias Kiqside.Storage.Postgres
{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
Application.put_env(:kiqside, :repo, RecoveryRepo)
Application.put_env(:kiqside, :namespace, "pg-probe-#{System.system_time()}")
start = fn -> RecoveryRepo.start_link(url: System.fetch_env!("KIQ_TEST_PG"), log: false) end
{:ok, _} = start.()
Kiqside.Storage.Schema.migrate(RecoveryRepo)
{:ok, 1} = Postgres.pause("default")
:ok = RecoveryRepo.stop()
{:error, _} = Postgres.stats()
{:ok, _} = start.()
{:ok, 1} = Postgres.resume("default")
IO.puts("PostgreSQL pool restart preserved control state")
