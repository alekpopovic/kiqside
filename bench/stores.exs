# Run against disposable databases with MIX_ENV=test mix run --no-start bench/stores.exs
defmodule StoreProbe do
  use Kiqside.Worker
  def perform([]), do: :ok
end

defmodule StoreRepo do
  use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
end

alias Kiqside.Storage.{ETS, Postgres, RedisBackend}
Application.put_env(:kiqside, :storage_only, true)
Application.put_env(:kiqside, :tenants, [])
Application.put_env(:kiqside, :namespace, "backend-#{System.system_time()}")
Application.put_env(:kiqside, :repo, StoreRepo)
System.fetch_env!("REDIS_URL")
{:ok, _} = Application.ensure_all_started(:kiqside)
{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
{:ok, _} = StoreRepo.start_link(url: System.fetch_env!("KIQ_TEST_PG"), log: false)
Kiqside.Storage.Schema.migrate(StoreRepo)
{:ok, _} = ETS.start_link([])

batch =
  for _ <- 1..1000 do
    j = Kiqside.Job.new(StoreProbe, [])
    {j, Kiqside.Codec.encode!(j), "unused", 0}
  end

expected = Enum.map(batch, &elem(&1, 1))

samples =
  for b <- [RedisBackend, ETS, Postgres] do
    :erlang.garbage_collect()
    before = :erlang.memory(:total)
    {gc, words, _} = :erlang.statistics(:garbage_collection)

    {elapsed, ^expected} =
      :timer.tc(fn ->
        {:ok, 1} = b.enqueue(batch)

        for _ <- batch do
          {:ok, t, raw} = b.reserve(["default"])
          {:ok, 1} = b.finish(t, :ok, 0)
          raw
        end
      end)

    {:ok, %{outstanding: 0, dead: 0}} = b.stats()
    {after_gc, after_words, _} = :erlang.statistics(:garbage_collection)

    %{
      backend: List.last(Module.split(b)),
      jobs: length(batch),
      elapsed_us: elapsed,
      jobs_per_second: round(length(batch) * 1_000_000 / elapsed),
      beam_delta_bytes: :erlang.memory(:total) - before,
      collections: after_gc - gc,
      reclaimed_words: after_words - words
    }
  end

IO.puts(Jason.encode!(samples, pretty: true))

if file = System.get_env("REPORT"),
  do: File.write!(file, Jason.encode!(samples, pretty: true) <> "\n")
