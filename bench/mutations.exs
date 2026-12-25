# Use Muzak's AST mutator directly to avoid its legacy ExUnit runner.
# MIX_ENV=test mix run --no-start bench/mutations.exs
alias Muzak.Mutators.Constants.Numbers
path = "lib/kiqside/execution/retry.ex"

ast =
  Code.string_to_quoted!(File.read!(path),
    literal_encoder: fn
      value, meta when is_number(value) -> {:ok, {:__block__, meta, [value]}}
      value, _ -> {:ok, value}
    end
  )

cases = Numbers.mutate(ast, fn :number -> 1 end)

defmodule ZeroDelay do
  def delay(_, _), do: 0
end

check = fn module ->
  :rand.seed(:exsss, {1, 2, 3})
  job = Kiqside.Job.new(__MODULE__, [])
  now = System.system_time(:millisecond) / 1000

  reasons = [Enum.to_list(1..50), String.duplicate("x", 600)]

  truncation =
    Enum.all?(reasons, fn reason ->
      {:dead, raw} = module.outcome(job, {:discard, reason})
      Jason.decode!(raw)["last_error"] == inspect(reason, limit: 20, printable_limit: 500)
    end)

  Application.put_env(:kiqside, :retry_strategy, ZeroDelay)
  {:schedule, custom} = module.outcome(job, {:error, :test})
  Application.delete_env(:kiqside, :retry_strategy)

  jitter =
    for _ <- 1..100 do
      {:schedule, j} = module.outcome(%{job | retry_count: 1}, {:error, :test})
      round(j.scheduled_at - now)
    end

  with {:schedule, %{retry_count: 1, scheduled_at: t}} <- module.outcome(job, {:retry, 0}),
       {:schedule, %{scheduled_at: s}} <- module.outcome(job, {:snooze, 0}),
       {:schedule, %{scheduled_at: b}} <- module.outcome(job, {:error, :test}),
       {:schedule, %{scheduled_at: c}} <-
         module.outcome(%{job | retry_count: 11, max_retries: 20}, {:error, :test}) do
    truncation and abs(custom.scheduled_at - now) < 0.5 and Enum.min_max(jitter) == {4, 5} and
      abs(t - now) < 0.5 and abs(s - now) < 0.5 and abs(b - now - 2) < 0.5 and
      abs(c - now - 3600) < 0.5
  else
    _ -> false
  end
end

true = check.(Kiqside.Retry)

survivors =
  for {%{mutated_ast: {:defmodule, meta, [_name, body]}, line: line}, i} <- Enum.with_index(cases),
      reduce: [] do
    acc ->
      name = Module.concat([RetryMutant, "Case#{i}"])
      Code.compile_quoted({:defmodule, meta, [name, body]})
      if check.(name), do: [line | acc], else: acc
  end

IO.inspect(%{
  total: length(cases),
  killed: length(cases) - length(survivors),
  surviving_lines: survivors
})

true = length(cases) > 0 and survivors == []
