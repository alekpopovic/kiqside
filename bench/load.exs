# MIX_ENV=test mix run --no-start bench/load.exs 5000
defmodule KiqsideBench do
  use Kiqside.Worker

  def perform([i]) do
    send(KiqsideBench, {:processed, i})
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
Application.put_env(:kiqside, :queues, default: 5)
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

start = System.monotonic_time(:microsecond)

1..count
|> Enum.chunk_every(250)
|> Task.async_stream(
  fn chunk ->
    {:ok, _} = KiqsideBench.enqueue_bulk(Enum.map(chunk, &[&1]))
    :ok
  end,
  timeout: 30_000,
  max_concurrency: 4
)
|> Enum.each(fn {:ok, :ok} -> :ok end)

submitted = System.monotonic_time(:microsecond)

if System.get_env("PRELOAD") == "1" do
  {:ok, %{queues: [%{size: ^count}]}} = Kiqside.stats()
  IO.puts("Preloaded #{count} jobs")
  Kiqside.resume(:default)
end

seen =
  for _ <- 1..count, into: MapSet.new() do
    receive do
      {:processed, i} -> i
    after
      10_000 -> raise "processing stalled"
    end
  end

KiqsideBench.drain(400)

true = seen == MapSet.new(1..count)

receive do
  {:processed, _} -> raise "duplicate work"
after
  0 -> :ok
end

Process.exit(observer, :kill)
total = System.monotonic_time(:microsecond) - start

IO.inspect(%{
  jobs: count,
  enqueue_ms: (submitted - start) / 1000,
  total_ms: total / 1000,
  jobs_per_second: round(count * 1_000_000 / total)
})
