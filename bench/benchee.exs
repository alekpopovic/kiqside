# Run with MIX_ENV=test mix run bench/benchee.exs against a dedicated Redis database.
defmodule LookupBench do
  use Kiqside.Worker
  def perform(_), do: :ok
end

{:ok, job} = LookupBench.enqueue_in([], 3600)

try do
  Benchee.run(
    %{
      "pending by ID" => fn -> {:ok, _} = Kiqside.pending(job.id) end,
      "queue stats" => fn -> {:ok, _} = Kiqside.stats() end
    },
    warmup: 1,
    time: 2,
    memory_time: 1,
    print: [fast_warning: false]
  )
after
  Kiqside.cancel(job.id)
end
