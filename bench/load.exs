# MIX_ENV=test mix run --no-start bench/load.exs 5000
defmodule KiqsideBench do
  use Kiqside.Worker

  def perform([i, at]) do
    send(KiqsideBench, {:processed, i, System.monotonic_time(:microsecond) - at})
    :ok
  end

  def drain(0), do: :ok

  def drain(n) do
    case Kiqside.stats() do
      {:ok, %{active: 0, scheduled: 0, dead: 0, queues: [%{size: 0}]}} ->
        :ok

      _ when n == 1 ->
        raise "queues did not drain"

      _ ->
        Process.sleep(25)
        drain(n - 1)
    end
  end
end

count = String.to_integer(List.first(System.argv(), "5000"))
true = count > 0
Process.register(self(), KiqsideBench)
Application.put_env(:kiqside, :namespace, "kiqside-bench-#{System.system_time()}")
Application.put_env(:kiqside, :tenants, [])
Application.put_env(:kiqside, :queues, default: String.to_integer(System.get_env("WORKERS", "5")))
Application.put_env(:kiqside, :batch_size, String.to_integer(System.get_env("BATCH_SIZE", "1")))
{:ok, _} = Application.ensure_all_started(:kiqside)
if System.get_env("PRELOAD") == "1", do: Kiqside.pause(:default)

observer =
  spawn(fn ->
    Stream.interval(5000)
    |> Enum.each(fn _ ->
      IO.inspect({System.system_time(:second), :erlang.memory(:total), Kiqside.stats()},
        label: "sample"
      )
    end)
  end)

info = fn ->
  {:ok, raw} = Kiqside.Storage.Adapter.command(["INFO"])

  Map.new(
    Regex.scan(
      ~r/^(used_memory|total_commands_processed|used_cpu_sys|used_cpu_user):([\d.]+)/m,
      raw
    ),
    fn [_, k, v] -> {k, elem(Float.parse(v), 0)} end
  )
end

{initial_reductions, _} = :erlang.statistics(:reductions)
{initial_gc, initial_words, _} = :erlang.statistics(:garbage_collection)
initial = info.()
start = System.monotonic_time(:microsecond)

pace = String.to_integer(System.get_env("RATE", "0"))

if pace > 0 do
  for i <- 1..count do
    due = start + div((i - 1) * 1_000_000, pace)
    Process.sleep(max(0, div(due - System.monotonic_time(:microsecond), 1000)))
    {:ok, _} = KiqsideBench.enqueue([i, System.monotonic_time(:microsecond)])
  end
else
  1..count
  |> Enum.chunk_every(250)
  |> Task.async_stream(
    fn chunk ->
      {:ok, _} =
        KiqsideBench.enqueue_bulk(Enum.map(chunk, &[&1, System.monotonic_time(:microsecond)]))

      :ok
    end,
    timeout: 30_000,
    max_concurrency: 4
  )
  |> Enum.each(fn {:ok, :ok} -> :ok end)
end

submitted = System.monotonic_time(:microsecond)

if System.get_env("PRELOAD") == "1" do
  {:ok, %{queues: [%{size: ^count}]}} = Kiqside.stats()
  IO.puts("Preloaded #{count} jobs")
  Kiqside.resume(:default)
end

samples =
  for _ <- 1..count do
    receive do
      {:processed, i, us} -> {i, us}
    after
      10_000 -> raise "processing stalled"
    end
  end

KiqsideBench.drain(400)

{ids, latencies} = Enum.unzip(samples)
seen = MapSet.new(ids)
true = seen == MapSet.new(1..count)

receive do
  {:processed, _, _} -> raise "duplicate work"
after
  0 -> :ok
end

Process.exit(observer, :kill)
total = System.monotonic_time(:microsecond) - start

final = info.()
{reductions, _} = :erlang.statistics(:reductions)
{gc, words, _} = :erlang.statistics(:garbage_collection)
sorted = Enum.sort(latencies)

report = %{
  jobs: count,
  workers: System.get_env("WORKERS", "5"),
  batch_size: System.get_env("BATCH_SIZE", "1"),
  rate: pace,
  queue_latency_us:
    Map.new([50, 95, 99], fn p ->
      {p, Enum.at(sorted, ceil(count * p / 100) - 1)}
    end),
  beam_bytes: :erlang.memory(:total),
  beam_schedulers: System.schedulers_online(),
  reductions_per_job: (reductions - initial_reductions) / count,
  garbage_collections: gc - initial_gc,
  reclaimed_words: words - initial_words,
  redis_bytes: final["used_memory"],
  redis_commands_per_job:
    (final["total_commands_processed"] - initial["total_commands_processed"]) / count,
  redis_cpu_percent:
    Enum.sum(
      for k <- ~w(used_cpu_sys used_cpu_user), do: (final[k] - initial[k]) * 100_000_000 / total
    ),
  enqueue_ms: (submitted - start) / 1000,
  total_ms: total / 1000,
  jobs_per_second: round(count * 1_000_000 / total)
}

IO.inspect(report)
if output = System.get_env("REPORT"), do: File.write!(output, Jason.encode!(report))

if baseline = System.get_env("BASELINE") do
  old = Jason.decode!(File.read!(baseline))
  true = Map.get(old, "rate", 0) == pace
  true = old["jobs"] == report.jobs

  for field <- [:workers, :batch_size] do
    true = Map.get(old, Atom.to_string(field), report[field]) == report[field]
  end

  if report.jobs_per_second < old["jobs_per_second"] * 0.9 or
       report.queue_latency_us[95] > old["queue_latency_us"]["95"] * 1.15 do
    raise "Queue performance regression"
  end
end

if budget = System.get_env("MAX_COMMANDS_PER_JOB") do
  if report.redis_commands_per_job > String.to_integer(budget),
    do: raise("Redis command budget exceeded")
end
