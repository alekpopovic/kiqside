defmodule Kiqside.Batch do
  @moduledoc false
  use GenServer
  alias Kiqside.{Config, Storage, Tenant}
  alias Kiqside.Storage.Reservations
  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  @impl true
  def init(state), do: {:ok, state}

  def reserve(queues) do
    if enabled?(), do: request({:reserve, queues}, nil), else: Storage.backend().reserve(queues)
  end

  def finish(token, :ok, us) do
    if enabled?(), do: request(:ack, {token, us}), else: Storage.backend().finish(token, :ok, us)
  end

  def finish(token, outcome, us), do: Storage.backend().finish(token, outcome, us)

  defp enabled?,
    do:
      Config.get(:batch_size, 1) > 1 and
        Storage.backend() in [Storage.RedisBackend, Storage.Postgres]

  defp batch_backend do
    if Storage.backend() == Storage.RedisBackend, do: Reservations, else: Storage.backend()
  end

  defp request(op, data),
    do: GenServer.call(__MODULE__, {{Tenant.current(), op}, data}, :infinity)

  @impl true
  def handle_call({key, value}, from, state) do
    {timer, rows} =
      Map.get_lazy(state, key, fn ->
        {Process.send_after(self(), {:flush, key}, 1), []}
      end)

    entries = [{from, value} | rows]

    if length(entries) >= window(key) and Process.cancel_timer(timer) != false do
      flush(key, entries, Map.delete(state, key))
    else
      {:noreply, Map.put(state, key, {timer, entries})}
    end
  end

  @impl true
  def handle_info({:flush, key}, state) do
    {{_, rows}, next} = Map.pop!(state, key)
    flush(key, rows, next)
  end

  defp window(key) do
    max_batch = Config.get(:batch_size, 1)

    if Config.get(:adaptive_batch, false),
      do: min(max_batch, Process.get({:window, key}, 8)),
      else: max_batch
  end

  defp flush({tenant, op} = key, rows, next) do
    if Config.get(:adaptive_batch, false) do
      current = window(key)
      target = if length(rows) >= current, do: current + 2, else: max(2, div(current, 2))
      Process.put({:window, key}, min(Config.get(:batch_size, 1), target))
    end

    Tenant.bind(tenant)

    rows
    |> Enum.reverse()
    |> Enum.chunk_every(Config.get(:batch_size, 1))
    |> Enum.each(&dispatch(op, &1))

    {:noreply, next}
  end

  defp dispatch(op, rows) do
    replies =
      case run(op, rows) do
        {:ok, list} -> list
        error -> List.duplicate(error, length(rows))
      end

    Enum.zip_with(rows, replies, fn {from, _}, reply -> GenServer.reply(from, reply) end)
  end

  defp run(:ack, rows) do
    with {:ok, counts} <- batch_backend().ack_many(Enum.map(rows, &elem(&1, 1))),
         do: {:ok, Enum.map(counts, &{:ok, &1})}
  end

  defp run({:reserve, queues}, rows) do
    n = length(rows)

    with {:ok, claims} <- batch_backend().reserve_many(queues, n) do
      {:ok,
       Enum.map(claims, fn [t, raw] -> {:ok, t, raw} end) ++
         List.duplicate({:ok, nil}, n - length(claims))}
    end
  end
end
