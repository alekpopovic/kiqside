Mix.install([{:oban, "2.21.1"}, {:postgrex, "0.23.1"}, {:jason, "~> 1.4"}])

defmodule Comparison.Repo do
  use Ecto.Repo, otp_app: :comparison, adapter: Ecto.Adapters.Postgres
end

defmodule Comparison.Job do
  use Oban.Worker, max_attempts: 1

  def perform(%Oban.Job{args: %{"id" => id, "at" => at}}) do
    send(Comparison.Job, {id, System.monotonic_time(:microsecond) - at})
    :ok
  end
end

alias Comparison.{Job, Repo}
Process.register(self(), Job)

Application.put_env(:comparison, Repo,
  url: System.fetch_env!("BENCH_PG"),
  log: false,
  pool_size: 10
)

{:ok, _} = Repo.start_link()

defmodule Comparison.Migration do
  use Ecto.Migration
  def up, do: Oban.Migration.up()
end

:ok = Ecto.Migrator.up(Repo, 1, Comparison.Migration, log: false)
{:ok, _} = Oban.start_link(repo: Repo, queues: [default: 32], plugins: false)
n = 5000
start = System.monotonic_time(:microsecond)

1..n
|> Enum.chunk_every(250)
|> Enum.each(fn chunk ->
  Oban.insert_all(
    Enum.map(chunk, &Job.new(%{"id" => &1, "at" => System.monotonic_time(:microsecond)}))
  )
end)

samples =
  for _ <- 1..n do
    receive do
      {id, us} when is_integer(id) -> {id, us}
    after
      30_000 -> raise "Oban stalled"
    end
  end

true =
  Enum.any?(1..400, fn _ ->
    Process.sleep(25)
    Repo.query!("SELECT count(*) FROM oban_jobs WHERE state='completed'").rows == [[n]]
  end)

total = System.monotonic_time(:microsecond) - start
{ids, waits} = Enum.unzip(samples)
true = MapSet.new(ids) == MapSet.new(1..n)

IO.puts(
  Jason.encode!(%{
    engine: "Oban",
    jobs: n,
    jobs_per_second: round(n * 1_000_000 / total),
    p95_us: Enum.at(Enum.sort(waits), 4749)
  })
)
