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

  defp enabled?, do: Config.get(:batch_size, 1) > 1 and Storage.backend() == Storage.RedisBackend

  defp request(op, data),
    do: GenServer.call(__MODULE__, {{Tenant.current(), op}, data}, :infinity)

  @impl true
  def handle_call({key, value}, from, state) do
    if not Map.has_key?(state, key), do: Process.send_after(self(), {:flush, key}, 1)
    {:noreply, Map.update(state, key, [{from, value}], &[{from, value} | &1])}
  end

  @impl true
  def handle_info({:flush, {tenant, op} = key}, state) do
    Tenant.bind(tenant)
    {rows, next} = Map.pop!(state, key)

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

  defp run({:reserve, queues}, rows) do
    n = length(rows)

    with {:ok, claims} <- Reservations.reserve_many(queues, n) do
      {:ok,
       Enum.map(claims, fn [t, raw] -> {:ok, t, raw} end) ++
         List.duplicate({:ok, nil}, n - length(claims))}
    end
  end
end
