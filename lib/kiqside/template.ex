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
end
