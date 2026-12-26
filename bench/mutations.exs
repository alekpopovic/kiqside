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

indexed = Enum.with_index(cases)

survivors =
  for {%{mutated_ast: {:defmodule, meta, [_name, body]}, line: line}, i} <- indexed,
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

# Exercise both sides of the retry budget and reject negative delays.
for {from, to, kind} <- [
      {"when n < max", "when n <= max", :exhausted},
      {"when n < max", "when n > max", :remaining},
      {"and delay >= 0", "and delay > 0", :zero},
      {"and delay >= 0", "and delay >= -1", :negative}
    ] do
  source = File.read!(path)
  true = String.contains?(source, from)
  mutant = Module.concat([RetryMutant, Macro.camelize(to_string(kind))])

  source
  |> String.replace("defmodule Kiqside.Retry do", "defmodule #{inspect(mutant)} do")
  |> String.replace(from, to)
  |> Code.compile_string()

  j = Kiqside.Job.new(__MODULE__, [])

  probe =
    case kind do
      :exhausted -> {%{j | retry_count: j.max_retries}, {:retry, 0}}
      :remaining -> {j, {:retry, 0}}
      :zero -> {j, {:snooze, 0}}
      :negative -> {j, {:snooze, -1}}
    end

  {job, outcome} = probe

  classify = fn
    {:dead, _} -> :dead
    {:schedule, next} -> {:schedule, next.retry_count}
  end

  true = classify.(Kiqside.Retry.outcome(job, outcome)) != classify.(mutant.outcome(job, outcome))
end

IO.puts("Killed 4 additional retry boundary mutants")

# Ensure backoff policy tests distinguish caps, linear growth and jitter bounds.
for {source, replacement, suffix, mode, expected} <- [
      {"min((n + 1) * base, cap)", "max((n + 1) * base, cap)", "Cap", :linear, 10},
      {"(n + 1) * base", "n * base", "Linear", :linear, 6},
      {"do: base", "do: base + 1", "Fixed", :fixed, 2},
      {":rand.uniform(", "10 + :rand.uniform(", "Jitter", :full_jitter, :bounded}
    ] do
  module = Module.concat([PolicyMutant, suffix])
  code = File.read!("lib/kiqside/execution/backoff.ex")
  true = String.contains?(code, source)

  code
  |> String.replace("defmodule Kiqside.Backoff", "defmodule #{inspect(module)}")
  |> String.replace(source, replacement)
  |> Code.compile_string()

  Application.put_env(:kiqside, :retry_delays, %{ZeroDelay => {mode, 2, 10}})
  job = %{worker: ZeroDelay, retry_count: if(suffix == "Cap", do: 10, else: 2)}
  correct = fn value -> if expected == :bounded, do: value in 1..10, else: value == expected end
  true = correct.(Kiqside.Backoff.delay(job, nil))
  false = correct.(module.delay(job, nil))
end

Application.delete_env(:kiqside, :retry_delays)
IO.puts("Killed 4 backoff policy mutants")
