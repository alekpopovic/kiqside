defmodule Kiqside.Nodes do
  @moduledoc "Node heartbeats expire after fifteen seconds."
  use GenServer
  alias Kiqside.Storage.{Adapter, Meta}
  @external_resource Path.expand("../../../priv/lua/nodes.lua", __DIR__)
  @script Kiqside.Storage.Adapter.script(File.read!(hd(@external_resource)))
  def start_link(id), do: GenServer.start_link(__MODULE__, id)
  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)
    {:ok, Base.url_encode64(:crypto.strong_rand_bytes(12)), 0}
  end

  @impl true
  def handle_info(:timeout, id) do
    publish(id)
    {:noreply, id, 5000}
  end

  def publish(id) do
    children = Supervisor.which_children(Kiqside.Tenant.supervisor())
    {:ok, host} = :inet.gethostname()
    active = for {_, pid, _, _} <- children, is_pid(pid), j = job_id(pid), do: j

    slow =
      for {id, elapsed, _} <- active, elapsed >= Kiqside.Config.get(:slow_job_seconds, 60), do: id

    if slow != [],
      do:
        :telemetry.execute([:kiqside, :jobs, :slow], %{count: length(slow)}, %{
          tenant: Kiqside.Tenant.current(),
          jobs: slow
        })

    data = %{
      id: id,
      node: node(),
      hostname: to_string(host),
      processors: length(children),
      active: Enum.map(active, &elem(&1, 0)),
      progress: Map.new(active, fn {id, _, percent} -> {id, percent} end),
      slow: slow,
      run_queue: :erlang.statistics(:run_queue),
      mailbox:
        Enum.sum(
          for {_, pid, _, _} <- children,
              is_pid(pid),
              {:message_queue_len, n} <- [Process.info(pid, :message_queue_len)],
              do: n
        ),
      cpu: cpu(),
      memory: :erlang.memory(:total),
      version: to_string(Application.spec(:kiqside, :vsn)),
      at: System.system_time(:second)
    }

    if Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend do
      query(id, Jason.encode!(data))
    else
      Meta.update("nodes", [], fn rows ->
        keep = Enum.reject(current(rows), &(&1["id"] == id))
        {:ok, [Jason.decode!(Jason.encode!(data)) | keep]}
      end)
    end
  end

  defp cpu do
    ms = System.monotonic_time(:millisecond)
    {cpu, _} = :erlang.statistics(:runtime)

    case Process.put(:cpu_sample, {ms, cpu}) do
      {then_ms, previous} when ms > then_ms ->
        Float.round(100 * (cpu - previous) / (ms - then_ms), 1)

      _ ->
        nil
    end
  end

  defp job_id(pid) do
    case Process.info(pid, :dictionary) do
      {:dictionary, dict} ->
        if id = Keyword.get(dict, :kiqside_job) do
          now = System.monotonic_time(:second)

          {id, now - Keyword.get(dict, :kiqside_started, now),
           Keyword.get(dict, :kiqside_progress)}
        end

      _ ->
        nil
    end
  end

  defp current(rows), do: Enum.filter(rows, &(&1["at"] > System.system_time(:second) - 15))

  defp portable do
    with {:ok, rows} <- Meta.read("nodes", []), do: {:ok, current(rows)}
  end

  def list,
    do:
      if(Kiqside.Storage.backend() == Kiqside.Storage.RedisBackend,
        do: query("", ""),
        else: portable()
      )

  defp query(id, json) do
    with {:ok, rows} <- Adapter.eval(@script, ~w(nodes node_data), [id, json]),
         do: {:ok, Enum.map(rows, &Jason.decode!/1)}
  end
end
