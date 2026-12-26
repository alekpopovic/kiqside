defmodule Kiqside.Template do
  @moduledoc """
  Define versioned workflows in application code. Implement steps/2 for
  every supported version. A caller-provided key identifies a single run.
  """
  @callback steps(pos_integer(), map()) :: [Kiqside.Flow.step()]
  def start(template, version, inputs, key)
      when is_integer(version) and version > 0 and is_map(inputs) and is_binary(key) do
    Kiqside.Flow.start(template.steps(version, inputs), "#{template}:#{version}:#{key}")
  end

  @doc "Expand one worker per argument list and pass their ordered outputs to the final worker."
  def parallel(worker, rows, join) when is_list(rows) and length(rows) in 1..999 do
    branches = for {args, i} <- Enum.with_index(rows), do: {"branch-#{i}", worker, args, []}
    names = Enum.map(branches, &elem(&1, 0))
    branches ++ [{"join", join, [], [after: names, pass_results: true]}]
  end

  @doc "Add branches to a running workflow using optimistic version checks."
  def expand(id, version, parent, branches) do
    steps =
      Enum.map(branches, fn {name, worker, args, opts} ->
        {name, worker, args, Keyword.update(opts, :after, [parent], &Enum.uniq([parent | &1]))}
      end)

    Kiqside.Flow.append(id, version, steps)
  end

  @doc """
  Append a parallel stage and its join in one version-checked write.
  The branches wait for parent. The join receives outputs in input order.
  Use a distinct stage name for each expansion of a running workflow.
  """
  def expand_join(id, version, parent, stage, worker, rows, join)
      when is_binary(parent) and is_binary(stage) and byte_size(stage) in 1..120 and
             is_list(rows) and length(rows) in 1..998 do
    branches =
      for {args, index} <- Enum.with_index(rows),
          do: {"#{stage}-#{index}", worker, args, [after: [parent]]}

    names = Enum.map(branches, &elem(&1, 0))

    Kiqside.Flow.append(
      id,
      version,
      branches ++ [{stage, join, [], [after: names, pass_results: true]}]
    )
  end

  def expand_join(_, _, _, _, _, _, _), do: {:error, :invalid_stage}

  @doc "Build a sequential template from {name,worker,args} entries."
  def sequence(entries) do
    Enum.map_reduce(entries, nil, fn {name, worker, args}, previous ->
      {{name, worker, args, [after: List.wrap(previous)]}, name}
    end)
    |> elem(0)
  end

  @doc "Return success and failure handlers for a named upstream step."
  def branch(parent, {ok, args}, {error, other}) do
    [
      {"#{parent}-success", ok, args, [after: [parent]]},
      {"#{parent}-failure", error, other, [after: [parent], condition: "failure"]}
    ]
  end

  @doc "Migrate a definition by appending only new steps after an identical versioned prefix."
  def migrate(id, expected, template, from, to, inputs)
      when is_integer(from) and is_integer(to) and to > from do
    old = template.steps(from, inputs)
    {prefix, extra} = Enum.split(template.steps(to, inputs), length(old))

    with true <- prefix == old and extra != [],
         {:ok, %{"request" => fp, "steps" => steps}} <- Kiqside.Flow.get(id),
         true <- length(steps) == length(old) and fingerprint(old) == fp do
      Kiqside.Flow.append(id, expected, extra)
    else
      false -> {:error, :incompatible_template}
      error -> error
    end
  end

  defp fingerprint(steps),
    do:
      Base.url_encode64(:crypto.hash(:sha256, :erlang.term_to_binary(steps, [:deterministic])),
        padding: false
      )
end
