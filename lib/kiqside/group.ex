defmodule Kiqside.Group do
  @moduledoc """
  Submit a batch to one queue, ordering it by ascending rank (0..9).
  Equal ranks preserve input order. Existing ready jobs keep their position.
  Use an opaque group label for a user or organization.
  """
  alias Kiqside.{Client, Job}

  @doc "Route ranks to shared priority queues across submissions. Processors rotate bands according to fair_every."
  def enqueue_ranked(group, rows), do: enqueue({:bands}, group, rows)

  def enqueue(queue, group, rows)
      when is_binary(group) and byte_size(group) in 1..80 and is_list(rows) and
             length(rows) in 1..1000 do
    with {:ok, items} <- Enum.reduce_while(rows, {:ok, []}, &prepare(&1, &2, queue, group)) do
      items
      |> Enum.reverse()
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(&elem(&1, 1))
      |> Client.submit_group()
    end
  end

  def enqueue(_, _, _), do: {:error, :invalid_group}

  defp prepare({rank, w, args}, {:ok, acc}, q, group) when rank in 0..9 and is_list(args) do
    q = if q == {:bands}, do: Job.priority_queue(rank), else: q

    case Job.prepare(w, args, [queue: q, metadata: %{"group" => group, "rank" => rank}], nil) do
      {:ok, j, raw} -> {:cont, {:ok, [{rank, {j, raw}} | acc]}}
      error -> {:halt, error}
    end
  end

  defp prepare(_, _, _, _), do: {:halt, {:error, :invalid_group}}
end
