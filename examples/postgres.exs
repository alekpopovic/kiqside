# MIX_ENV=test KIQ_TEST_PG=postgres://... mix run --no-start examples/postgres.exs
defmodule Demo.Repo do
  use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
end

defmodule Demo.Save do
  use Kiqside.Worker
  def perform([id]), do: {:ok, %{saved: id}}
end

url = System.fetch_env!("KIQ_TEST_PG")
Application.put_env(:kiqside, Demo.Repo, url: url, pool_size: 8, log: false)
Application.put_env(:kiqside, :storage, Kiqside.Storage.Postgres)
Application.put_env(:kiqside, :repo, Demo.Repo)
Application.put_env(:kiqside, :namespace, "demo-#{System.system_time()}")
Application.put_env(:kiqside, :tenants, [])
{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
{:ok, _} = Demo.Repo.start_link()
Kiqside.Storage.Schema.migrate(Demo.Repo)
Kiqside.Outbox.upgrade(Demo.Repo)
{:ok, _} = Application.ensure_all_started(:kiqside)

{:ok, %{delivery: j}} =
  Ecto.Multi.new() |> Kiqside.Outbox.add(:delivery, Demo.Save, [42]) |> Demo.Repo.transaction()

{:ok, 1} = Kiqside.Outbox.flush(Demo.Repo)

true =
  Enum.any?(1..100, fn _ ->
    Process.sleep(50)
    Kiqside.result(j.id) == {:ok, %{"saved" => 42}}
  end)

IO.puts("Committed outbox delivery completed on PostgreSQL")
