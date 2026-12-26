# Use a dedicated Redis. Duration in seconds, or set JOBS for an exact count.
defmodule Endurance do
  use Kiqside.Worker

  def perform([seq, at]) do
    send(Endurance, {seq, System.monotonic_time(:microsecond) - at})
    :ok
  end

  def run(first, last, size) do
    started = System.monotonic_time(:microsecond)

    for group <- Enum.chunk_every(first..last, min(size, 500)) do
      {:ok, _} = enqueue_bulk(Enum.map(group, &[&1, System.monotonic_time(:microsecond)]))
    end

    samples =
      for _ <- first..last do
        receive do
          {seq, latency} when is_integer(seq) -> {seq, latency}
        after
          60_000 -> raise "stalled at #{first}"
        end
      end

    {ids, us} = Enum.unzip(samples)
    true = Enum.sort(ids) == Enum.to_list(first..last)
    sorted = Enum.sort(us)
    elapsed = System.monotonic_time(:microsecond) - started

    IO.puts(
      Jason.encode!(%{
        at: System.system_time(:second),
        completed: last,
        elapsed_us: elapsed,
        beam_bytes: :erlang.memory(:total),
        p95_us: Enum.at(sorted, ceil(length(us) * 0.95) - 1),
        p99_us: Enum.at(sorted, ceil(length(us) * 0.99) - 1)
      })
    )
  end
end

Process.register(self(), Endurance)

for {k, v} <- [
      namespace: "endurance-#{System.system_time()}",
      queues: [default: 32],
      tenants: [],
      batch_size: 32,
      result_ttl: 60
    ],
    do: Application.put_env(:kiqside, k, v)

{:ok, _} = Application.ensure_all_started(:kiqside)
seconds = String.to_integer(System.get_env("SECONDS_TO_RUN", "86400"))
jobs = String.to_integer(System.get_env("JOBS", "0"))
size = String.to_integer(System.get_env("WINDOW", "10000"))
true = jobs >= 0 and size > 0 and seconds > 0
started_at = System.monotonic_time(:millisecond)
deadline = started_at + seconds * 1000

verified =
  Stream.iterate(1, &(&1 + size))
  |> Enum.reduce_while(0, fn first, done ->
    cond do
      jobs > 0 and first > jobs ->
        {:halt, done}

      jobs == 0 and System.monotonic_time(:millisecond) >= deadline ->
        {:halt, done}

      true ->
        last = if jobs > 0, do: min(jobs, first + size - 1), else: first + size - 1
        Endurance.run(first, last, size)

        if jobs == 0,
          do: Process.sleep(min(5000, max(0, deadline - System.monotonic_time(:millisecond))))

        {:cont, last}
    end
  end)

IO.puts("Elapsed seconds: #{div(System.monotonic_time(:millisecond) - started_at, 1000)}")
IO.puts("Verified jobs: #{verified}")

true =
  Enum.any?(1..200, fn _ ->
    Process.sleep(25)
    match?({:ok, %{active: 0, dead: 0, scheduled: 0, queues: [%{size: 0}]}}, Kiqside.stats())
  end)

receive do
  {seq, _} when is_integer(seq) -> raise "duplicate #{seq}"
after
  0 -> IO.puts("Drained")
end
