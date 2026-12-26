defmodule Mix.Tasks.Kiqside.Import do
  use Mix.Task
  @shortdoc "Validate a JSONL export and optionally enqueue allowlisted jobs"
  @moduledoc """
  Use mix kiqside.import jobs.jsonl to validate a normalized export.
  Each line needs a stable source id, worker module name, args and optional queue.
  Use --apply after draining the source system. Request keys suppress repeats.
  """
  def run([path]), do: process(path, false)

  def run([path, "--apply"]) do
    Kiqside.CLI.run("doctor", [])
    process(path, true)
  end

  def run(_), do: Mix.raise("Expected jobs.jsonl [--apply]")

  defp process(path, apply?) do
    Mix.Task.run("app.config")
    workers = Map.new(Kiqside.Config.get(:workers, []), &{inspect(&1), &1})
    rows = path |> File.stream!() |> Stream.with_index(1) |> Stream.map(&parse(&1, workers))
    count = Enum.count(rows)
    if apply?, do: Enum.each(rows, &submit/1)
    Mix.shell().info("#{count} jobs #{if apply?, do: "submitted", else: "validated"}")
  end

  defp parse({line, n}, workers) do
    with {:ok, %{"id" => id, "worker" => name, "args" => args} = row}
         when is_binary(id) and byte_size(id) in 1..220 <- Jason.decode(line),
         {:ok, w} <- Map.fetch(workers, name),
         opts = [queue: Map.get(row, "queue", "default")],
         {:ok, _} <- Kiqside.Job.build(w, args, opts) do
      {n, "import:" <> id, [{"import", w, args, opts}]}
    else
      _ -> Mix.raise("Invalid job on line #{n}")
    end
  end

  defp submit({n, key, steps}) do
    case Kiqside.Flow.start(steps, key) do
      {:ok, _} -> :ok
      _ -> Mix.raise("Submission failed on line #{n}. Reuse the same IDs on retry.")
    end
  end
end
