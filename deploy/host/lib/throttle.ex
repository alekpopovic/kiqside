defmodule KiqsideHost.Throttle do
  use GenServer
  import Plug.Conn
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def init(opts) when is_atom(opts) and not is_nil(opts), do: opts

  def init(nil) do
    Process.send_after(self(), :cleanup, 60000)
    {:ok, {0, %{}}}
  end

  def call(%{method: "GET"} = conn, :login), do: call(conn, :login_page)

  def call(conn, scope) do
    limit = if scope in [:login, :login_page], do: 20, else: 300

    if allow(scope, conn.remote_ip, limit),
      do: conn,
      else:
        conn
        |> put_resp_header("retry-after", "60")
        |> send_resp(429, "Rate limit exceeded")
        |> halt()
  end

  defp allow(scope, ip, limit) do
    if Process.whereis(KiqsideHost.Repo) do
      bucket = Atom.to_string(scope) <> ":" <> to_string(:inet.ntoa(ip))

      case KiqsideHost.Repo.query(
             "INSERT INTO kiqside_limits VALUES($1,floor(extract(epoch from now())/60)::bigint,1) ON CONFLICT(bucket,minute) DO UPDATE SET n=kiqside_limits.n+1 RETURNING n",
             [bucket]
           ) do
        {:ok, %{rows: [[n]]}} -> n <= limit
        _ -> false
      end
    else
      GenServer.call(__MODULE__, {scope, ip, limit})
    end
  end

  def handle_info(:cleanup, state) do
    KiqsideHost.Repo.query!("DELETE FROM kiqside_drafts WHERE expires<=now()")

    KiqsideHost.Repo.query(
      "DELETE FROM kiqside_limits WHERE minute<floor(extract(epoch from now())/60)-1"
    )

    Process.send_after(self(), :cleanup, 60000)
    {:noreply, state}
  end

  def handle_call({scope, ip, limit}, _, {period, counts}) do
    minute = div(System.system_time(:second), 60)
    counts = if minute == period, do: counts, else: %{}
    updated = Map.update(counts, {scope, ip}, 1, &(&1 + 1))
    {:reply, updated[{scope, ip}] <= limit, {minute, updated}}
  end
end
