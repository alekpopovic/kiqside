defmodule Kiqside.Saga do
  @moduledoc """
  Sequential steps with reverse compensations. Pass a list of {worker,args,undo_worker,undo_args}.
  Each compensation is a normal retryable job. Both directions should be idempotent.
  """
  @spec enqueue([{module(), list(), module(), list()}]) :: Kiqside.Workflow.response()
  def enqueue(steps) when is_list(steps) and length(steps) in 1..500 do
    last = length(steps) - 1
    indexed = Enum.with_index(steps)

    forward =
      for {{w, args, _, _}, i} <- indexed,
          do: {i, w, args, [after: if(i == 0, do: [], else: [i - 1])]}

    undo =
      for {{_, _, w, args}, i} <- Enum.reverse(indexed), i < last do
        deps = if i == last - 1, do: [i, last], else: [i, last, {:undo, i + 1}]
        {{:undo, i}, w, args, [condition: "compensate", after: deps]}
      end

    if length(forward) == length(steps),
      do: Kiqside.Workflow.enqueue(forward ++ undo),
      else: {:error, :invalid_saga}
  end

  def enqueue(_), do: {:error, :invalid_saga}
end
