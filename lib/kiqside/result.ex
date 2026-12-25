defmodule Kiqside.Result do
  @moduledoc "Worker outputs are retained with the job status and subject to the same payload and encryption settings."
  alias Kiqside.{Codec, Payload, Storage}

  def encode(job, value) do
    envelope = %Kiqside.Job{id: job.id, worker: "result", queue: job.queue, args: [value]}

    case Payload.validate(envelope) do
      {:ok, _} -> {:value, Codec.encode!(envelope)}
      _ -> {:dead, Codec.encode!(%{job | last_error: "invalid_result"})}
    end
  end

  def get(id) do
    if Kiqside.Testing.local?() do
      Map.fetch(Process.get({__MODULE__, :values}, %{}), id) |> local()
    else
      with {:ok, raw} <- Storage.backend().value(id), do: decode(raw, id)
    end
  end

  defp local(:error), do: {:error, :not_found}
  defp local(other), do: other
  defp decode(nil, _), do: {:error, :not_found}

  defp decode(raw, id) do
    %{"args" => [value], "worker" => "result", "id" => ^id} =
      raw |> Jason.decode!() |> Codec.unpack()

    {:ok, value}
  rescue
    _ -> {:error, :invalid_result}
  end

  def inputs(%{pass_results: false} = job), do: {:ok, job}

  def inputs(job) do
    results = Enum.map(job.depends_on, &get/1)

    if Enum.all?(results, &match?({:ok, _}, &1)),
      do: {:ok, %{job | args: job.args ++ Enum.map(results, &elem(&1, 1))}},
      else: {:error, :missing_result}
  end
end
