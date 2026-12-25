defmodule Kiqside.Client do
  @moduledoc false
  alias Kiqside.Job
  alias Kiqside.Storage.Adapter

  def enqueue(worker, args, opts \\ []), do: submit(worker, args, opts, nil)

  def enqueue_at(worker, args, %DateTime{} = at, opts),
    do: submit(worker, args, opts, DateTime.to_unix(at, :millisecond) / 1000)

  def enqueue_at(_, _, _, _), do: {:error, :invalid_datetime}
  def enqueue_in(worker, args, seconds, opts \\ [])

  def enqueue_in(worker, args, seconds, opts) when is_integer(seconds) and seconds >= 0,
    do: submit(worker, args, opts, System.system_time(:millisecond) / 1000 + seconds)

  def enqueue_in(_, _, _, _), do: {:error, :invalid_delay}

  def cron(worker, args, opts, slot),
    do: submit(worker, args, Keyword.put(opts, :unique_for, 120), nil, slot)

  @external_resource Path.expand("../../priv/lua/insert.lua", __DIR__)
  @insert Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  defp submit(worker, args, opts, at, slot \\ nil) do
    with {:ok, job} <- Job.build(worker, args, opts),
         job = %{job | scheduled_at: at},
         {:ok, json} <- Kiqside.Codec.encode(job),
         {:ok, 1} <-
           Kiqside.Testing.dispatch([job], fn ->
             Adapter.eval(@insert, ["queue:#{job.queue}", "schedule", slot || unique(job)], [
               json,
               at || "",
               job.unique_for
             ])
           end) do
      wake(job.queue)
      Kiqside.Telemetry.emit(:enqueue, job)
      {:ok, job}
    else
      {:ok, 0} -> {:error, :duplicate}
      error -> error
    end
  end

  defp unique(%{unique_for: 0}), do: "unused"

  defp unique(job) do
    identity = Jason.encode!([job.worker, job.queue, job.args])
    "unique:" <> Base.encode16(:crypto.hash(:sha256, identity))
  end

  @external_resource Path.expand("../../priv/lua/bulk.lua", __DIR__)
  @bulk Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def enqueue_bulk(worker, rows, opts), do: enqueue_batch(worker, rows, nil, opts)

  def enqueue_batch(worker, rows, callback, opts)
      when is_list(rows) and length(rows) in 1..1000 do
    with {:ok, pairs} <- prepare(worker, rows, opts),
         {:ok, all} <- append_callback(pairs, callback) do
      submit_group(all)
    end
  end

  def enqueue_batch(_, _, _, _), do: {:error, :invalid_batch}

  def submit_group(all) do
    keys = Enum.flat_map(all, fn {job, _} -> ["queue:#{job.queue}", unique(job)] end)
    args = Enum.flat_map(all, fn {job, json} -> [job.unique_for, json] end)
    jobs = Enum.map(all, &elem(&1, 0))

    case Kiqside.Testing.dispatch(jobs, fn -> Adapter.eval(@bulk, keys, args) end) do
      {:ok, 1} ->
        jobs |> Enum.map(& &1.queue) |> Enum.uniq() |> Enum.each(&wake/1)
        Enum.each(jobs, &Kiqside.Telemetry.emit(:enqueue, &1))
        {:ok, jobs}

      {:ok, 0} ->
        {:error, :duplicate}

      error ->
        error
    end
  end

  defp append_callback(pairs, nil), do: {:ok, Enum.reverse(pairs)}

  defp append_callback(pairs, {worker, args}) do
    ids = Enum.map(pairs, fn {j, _} -> j.id end)

    with {:ok, callback} <- prepare(worker, [args], depends_on: ids),
         do: {:ok, Enum.reverse(pairs, callback)}
  end

  defp append_callback(pairs, callbacks) when is_list(callbacks) do
    ids = Enum.map(pairs, fn {j, _} -> j.id end)

    Enum.reduce_while(callbacks, {:ok, Enum.reverse(pairs)}, fn
      {mode, {worker, args}}, {:ok, acc} when mode in [:success, :failure, :complete] ->
        case prepare(worker, [args], depends_on: ids, condition: Atom.to_string(mode)) do
          {:ok, callback} -> {:cont, {:ok, acc ++ callback}}
          error -> {:halt, error}
        end

      _, _ ->
        {:halt, {:error, :invalid_callback}}
    end)
  end

  defp append_callback(_, _), do: {:error, :invalid_callback}

  defp prepare(worker, rows, opts) do
    Enum.reduce_while(rows, {:ok, []}, fn args, {:ok, acc} ->
      with {:ok, job} <- Job.build(worker, args, opts),
           {:ok, json} <- Kiqside.Codec.encode(job) do
        {:cont, {:ok, [{job, json} | acc]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  def publish_outbox(job) do
    keys = ["queue:#{job.queue}", "schedule", "outbox:#{job.id}"]

    case Adapter.eval(@insert, keys, [Kiqside.Codec.encode!(job), "", 604_800]) do
      {:ok, 1} -> Kiqside.Telemetry.emit(:enqueue, job)
      {:ok, 0} -> :ok
      error -> error
    end
  end

  defp wake(queue) do
    if Process.whereis(Kiqside.Wakeup) do
      Registry.dispatch(Kiqside.Wakeup, {Kiqside.Tenant.current(), queue}, fn rows ->
        for {pid, _} <- rows, do: send(pid, :wake)
      end)
    end
  end
end
