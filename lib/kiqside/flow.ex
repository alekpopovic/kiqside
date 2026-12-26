defmodule Kiqside.Flow do
  @moduledoc """
  Managed workflows use string step names and retain their encoded definitions per tenant.
  A failed submission can have an uncertain outcome. Inspect the recorded IDs before resubmitting.
  """
  alias Kiqside.{Client, Storage, Workflow}
  alias Kiqside.Storage.Meta

  @compile {:no_warn_undefined, Kiqside.Tracing}
  defp traced(id, operation, previous, fun) do
    if Kiqside.Tracing in Kiqside.Config.get(:middleware, []) do
      Kiqside.Tracing.workflow(id, operation, previous, fun)
    else
      fun.()
    end
  end

  @type step :: {String.t(), module(), list(), keyword()}
  @type response :: {:ok, map()} | {:error, term()}
  @doc "Validate the full definition without submitting jobs or invoking workers."
  def preview(steps) do
    with {:ok, rows} <- prepare("preview", steps, %{}) do
      {:ok,
       Enum.map(rows, fn {j, _} ->
         %{
           step: j.workflow_step,
           queue: j.queue,
           condition: j.condition,
           dependencies: length(j.depends_on),
           signal: j.await
         }
       end)}
    end
  end

  @doc """
  Simulate branch decisions without submitting work. Map step names to
  "ack" (default), "dead" or "cancelled". Unresolved signals, result
  comparisons and external dependencies remain pending. Skips acknowledge
  the step, as in the executor. Timing and retries are excluded.
  """
  def simulate(steps, outcomes) when is_map(outcomes) do
    with {:ok, rows} <- prepare("simulation", steps, %{}) do
      validate_simulation(rows, outcomes)
    end
  end

  def simulate(_, _), do: {:error, :invalid_outcomes}

  defp validate_simulation(rows, outcomes) do
    names = MapSet.new(rows, fn {job, _} -> job.workflow_step end)

    if Enum.all?(outcomes, fn {name, value} ->
         name in names and value in ~w(ack dead cancelled)
       end) do
      simulate_rows(rows, outcomes)
    else
      {:error, :invalid_outcomes}
    end
  end

  defp simulate_rows(rows, outcomes) do
    {plan, _} =
      Enum.map_reduce(rows, %{}, fn {job, _}, statuses ->
        results = Enum.map(job.depends_on, &statuses[&1])

        {action, status} =
          simulate_step(job, results, Map.get(outcomes, job.workflow_step, "ack"))

        {%{step: job.workflow_step, action: action, status: status},
         Map.put(statuses, job.id, status)}
      end)

    {:ok, plan}
  end

  defp simulate_step(%{await: signal}, _, _) when not is_nil(signal), do: {:wait, nil}

  defp simulate_step(job, results, outcome) do
    case Kiqside.Executor.decision(job, results) do
      :run when not is_nil(job.match_result) -> {:wait, nil}
      :run -> {:run, outcome}
      :skip -> {:skip, "ack"}
      :wait -> {:wait, nil}
      {:discard, reason} -> {reason, "dead"}
    end
  end

  @doc "Start a keyed child workflow whose roots depend on a named parent step."
  def child(id, parent, steps, key) when is_list(steps) and is_binary(key) and key != "" do
    with {:ok, flow} <- get(id),
         :ok <- replayable(flow),
         {:ok, job} <- step_id(id, parent),
         {:ok, _} <- preview(steps) do
      nested = Enum.map(steps, &attach_parent(&1, job))

      result =
        traced(id, "child", flow["steps"], fn ->
          start(nested, digest(:erlang.term_to_binary({id, parent, key})))
        end)

      with {:ok, %{"id" => child}} = reply <- result do
        event(id, "child", %{"name" => parent, "child_id" => child})
        reply
      end
    end
  end

  defp attach_parent({name, w, args, opts}, job) do
    opts =
      if Keyword.get(opts, :after, []) == [],
        do: Keyword.update(opts, :requires, [job], &[job | &1]),
        else: opts

    {name, w, args, opts}
  end

  @spec start([step()]) :: response()
  def start(steps) do
    id = Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)

    traced(id, "start", [], fn ->
      with {:ok, rows} <- prepare(id, steps, %{}) do
        submit(id, rows, 0)
      end
    end)
  end

  @doc "Start once per tenant and request key. Reusing a key for different steps is rejected."
  @spec start([step()], binary()) :: response()
  def start(steps, key) when is_binary(key) and byte_size(key) in 1..256 do
    id = "req-" <> digest(key)
    fingerprint = digest(:erlang.term_to_binary(steps, [:deterministic]))

    case get(id) do
      {:error, :not_found} ->
        traced(id, "start", [], fn -> start_request(id, steps, fingerprint) end)

      result ->
        existing(result, fingerprint)
    end
  end

  def start(_, _), do: {:error, :invalid_request_key}

  defp start_request(id, steps, fingerprint) do
    with {:ok, rows} <- prepare(id, steps, %{}) do
      case attempt(id, rows, 0, 10, fingerprint) do
        {:error, :conflict} -> existing(get(id), fingerprint)
        result -> result
      end
    end
  end

  defp digest(value), do: Base.url_encode64(:crypto.hash(:sha256, value), padding: false)

  defp existing({:ok, %{"request" => fp, "id" => id}}, fp),
    do: {:ok, %{"id" => id, "version" => 1}}

  defp existing({:ok, _}, _), do: {:error, :request_mismatch}
  defp existing(error, _), do: error

  @spec list() :: {:ok, [binary()]} | {:error, term()}
  def list, do: Meta.read("flows", [])

  @spec get(binary()) :: response()
  def get(id) when is_binary(id) do
    case Meta.read("flow:" <> id, nil) do
      {:ok, nil} -> {:error, :not_found}
      other -> other
    end
  end

  @spec status(binary()) :: response()
  def status(id) do
    with {:ok, f} <- get(id) do
      if f["state"] == "archived", do: {:ok, f}, else: live_status(f)
    end
  end

  defp live_status(flow) do
    with {:ok, states} <- Storage.backend().results(Enum.map(flow["steps"], & &1["id"])) do
      steps =
        Enum.zip_with(flow["steps"], states, fn step, state ->
          step |> Map.delete("raw") |> Map.put("status", state)
        end)

      {:ok, %{flow | "steps" => steps}}
    end
  end

  defp prepare(id, steps, prior) when is_list(steps) and length(steps) in 1..1000 do
    with {:ok, _, pairs} <- Enum.reduce_while(steps, {:ok, prior, []}, &build(id, &1, &2)),
         do: {:ok, Enum.reverse(pairs)}
  end

  defp prepare(_, _, _), do: {:error, :invalid_workflow}

  defp build(id, {name, w, args, opts}, acc) when is_binary(name) and byte_size(name) in 1..128 do
    if Keyword.keyword?(opts) do
      Workflow.build(
        {name, w, args, Keyword.merge(opts, workflow_id: id, workflow_step: name)},
        acc
      )
    else
      {:halt, {:error, :invalid_step}}
    end
  end

  defp build(_, _, _), do: {:halt, {:error, :invalid_step}}

  defp submit(id, rows, version), do: attempt(id, rows, version, 10, nil)

  defp attempt(id, rows, version, n, fp) do
    case commit(id, rows, version, fp) do
      {:error, :archived} ->
        {:error, :archived}

      {:error, :stale_version} ->
        {:error, :conflict}

      {:error, :conflict} when n > 0 ->
        Process.sleep(:rand.uniform(10))
        attempt(id, rows, version, n - 1, fp)

      {:error, {:submission, _, _}} = error ->
        recover_commit(id, rows, version, error)

      result ->
        result
    end
  end

  defp recover_commit(id, rows, version, error) do
    with {:ok, flow} <- get(id),
         true <- flow["version"] >= version + 1,
         ids = MapSet.new(flow["steps"], & &1["id"]),
         true <- Enum.all?(rows, fn {j, _} -> MapSet.member?(ids, j.id) end) do
      {:ok, %{"id" => id, "version" => version + 1}}
    else
      _ -> error
    end
  end

  defp commit(id, rows, version, fp) do
    entries =
      for {j, raw} <- rows,
          do: %{
            "name" => j.workflow_step,
            "await" => j.await,
            "id" => j.id,
            "raw" => raw,
            "depends_on" => j.depends_on
          }

    default = %{"request" => fp, "id" => id, "version" => 0, "steps" => [], "state" => "running"}

    key = "flow:" <> id

    with {:ok, [old, index]} <- Meta.fetch_pair(key, "flows"),
         previous = if(old, do: Jason.decode!(old), else: default),
         true <- previous["version"] == version,
         {:ok, flow} <- extend(previous, entries, version),
         ids = if(index, do: Jason.decode!(index), else: []),
         recent = Enum.take([id | List.delete(ids, id)], 1000),
         changes = [{key, old, Jason.encode!(flow)}, {"flows", index, Jason.encode!(recent)}],
         {:ok, _} <- Client.submit_group(rows, changes) do
      event(id, "submitted", %{"version" => flow["version"]})
      {:ok, Map.take(flow, ~w(id version))}
    else
      {:error, :archived} -> {:error, :archived}
      false -> {:error, :stale_version}
      {:error, :conflict} = error -> error
      {:error, reason} -> {:error, {:submission, id, reason}}
    end
  end

  defp extend(%{"state" => "archived"}, _, _), do: {:error, :archived}

  defp extend(flow, entries, version) do
    if flow["version"] == version and length(flow["steps"]) + length(entries) <= 1000 do
      {:ok,
       Map.merge(flow, %{
         "version" => version + 1,
         "steps" => flow["steps"] ++ entries,
         "submitted_at" => System.system_time(:second)
       })}
    else
      {:error, :conflict}
    end
  end

  @spec pause(binary()) :: response()
  def pause(id), do: change(id, "paused")
  @spec resume(binary()) :: response()
  def resume(id), do: change(id, "running")

  defp change(id, state) do
    with {:ok, flow} <-
           Meta.update("flow:" <> id, nil, fn
             nil -> {:error, :not_found}
             %{"state" => "archived"} -> {:error, :archived}
             flow -> {:ok, %{flow | "state" => state}}
           end) do
      event(id, state, %{})
      {:ok, flow}
    end
  end

  @spec history(binary()) :: {:ok, [map()]} | {:error, term()}
  def history(id), do: Meta.read("flow-events:" <> id, [])
  def event(nil, _, _), do: :ok

  def event(id, kind, data) do
    entry = Map.merge(data, %{"event" => kind, "at" => System.system_time(:millisecond)})

    Meta.update("flow-events:" <> id, [], fn rows ->
      {:ok, Enum.take([entry | rows], Kiqside.Config.get(:history_limit, 1000))}
    end)
  end

  @doc "Release steps waiting on this named event. Authorize external callers before invoking."
  def signal(id, name) when is_binary(name) do
    with {:ok, _} <- Meta.update("flow:" <> id, nil, &release(&1, name)) do
      event(id, "signal", %{"name" => name})
      :ok
    end
  end

  defp release(nil, _), do: {:error, :not_found}
  defp release(%{"state" => "archived"}, _), do: {:error, :archived}

  defp release(f, name) do
    if Enum.any?(f["steps"], &(&1["await"] == name)) do
      {:ok, Map.update(f, "signals", [name], &Enum.uniq([name | &1]))}
    else
      {:error, :unknown_signal}
    end
  end

  def approve(id, name), do: signal(id, "approve:" <> name)
  def gate(nil), do: :ok

  def gate(id), do: gate(id, nil)
  def gate(nil, nil), do: :ok

  def gate(id, signal) do
    case get(id) do
      {:ok, %{"state" => "running"} = flow} ->
        if is_nil(signal) or signal in Map.get(flow, "signals", []), do: :ok, else: {:snooze, 1}

      _ ->
        {:snooze, 1}
    end
  end

  @spec append(binary(), pos_integer(), [step()]) :: response()
  def append(id, version, steps) do
    with {:ok, f} <- get(id) do
      prior = Map.new(f["steps"], &{&1["name"], %{id: &1["id"]}})
      traced(id, "append", f["steps"], fn -> append_steps(id, steps, prior, version) end)
    end
  end

  defp append_steps(id, steps, prior, version) do
    with {:ok, rows} <- prepare(id, steps, prior), do: submit(id, rows, version)
  end

  @spec step_id(binary(), binary()) :: {:ok, binary()} | {:error, term()}
  def step_id(id, name) do
    with {:ok, f} <- get(id) do
      case Enum.find(f["steps"], &(&1["name"] == name)) do
        nil -> {:error, :unknown_step}
        s -> {:ok, s["id"]}
      end
    end
  end

  @doc "Fork the selected step and its descendants with fresh IDs, preserving edges to prior completed steps."
  @spec replay(binary(), binary()) :: response()
  def replay(id, name) do
    with {:ok, f} <- get(id),
         :ok <- replayable(f),
         {:ok, root} <- step_id(id, name),
         {:ok, steps, _} <- Enum.reduce_while(f["steps"], {:ok, [], %{}}, &fork(root, &1, &2)) do
      traced(id, "replay", f["steps"], fn -> start(Enum.reverse(steps)) end)
    end
  end

  defp replayable(%{"state" => "archived"}), do: {:error, :archived}
  defp replayable(_), do: :ok

  defp fork(root, s, {:ok, steps, names} = acc) do
    if s["id"] == root or Enum.any?(s["depends_on"], &Map.has_key?(names, &1)) do
      case Kiqside.Job.decode(s["raw"]) do
        {:ok, j} ->
          {parents, external} = Enum.split_with(j.depends_on, &Map.has_key?(names, &1))

          opts =
            j
            |> Map.take(
              ~w(queue tags metadata max_retries timeout await condition pass_results match_result unique_for)a
            )
            |> Map.to_list()
            |> Keyword.merge(after: Enum.map(parents, &names[&1]), requires: external)

          step = {s["name"], j.worker, j.args, opts}
          {:cont, {:ok, [step | steps], Map.put(names, j.id, s["name"])}}

        error ->
          {:halt, error}
      end
    else
      {:cont, acc}
    end
  end
end
