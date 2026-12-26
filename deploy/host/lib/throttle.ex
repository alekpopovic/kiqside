defmodule KiqsideHost.Throttle do
  use GenServer
  import Plug.Conn
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def init(opts) when is_atom(opts) and not is_nil(opts), do: opts
  def init(nil), do: {:ok, {0, %{}}}

  def call(conn, scope) do
    limit = if scope == :login, do: 20, else: 300

    if GenServer.call(__MODULE__, {scope, conn.remote_ip, limit}),
      do: conn,
      else:
        conn
        |> put_resp_header("retry-after", "60")
        |> send_resp(429, "Rate limit exceeded")
        |> halt()
  end

  def handle_call({scope, ip, limit}, _, {period, counts}) do
    minute = div(System.system_time(:second), 60)
    counts = if minute == period, do: counts, else: %{}
    updated = Map.update(counts, {scope, ip}, 1, &(&1 + 1))
    {:reply, updated[{scope, ip}] <= limit, {minute, updated}}
  end
end
