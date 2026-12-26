defmodule KiqsideHost.Activity do
  @moduledoc """
  Hourly counts for the bundled host. Workers publish cumulative counts per boot
  so a repeated flush cannot double count events. A hard crash can lose the
  current unflushed interval. No arguments, job IDs or return values are stored.
  """
  use GenServer
  alias KiqsideHost.Repo
  alias Kiqside.Tenant
  require Logger

  def migrate do
    Repo.query!("""
    CREATE TABLE IF NOT EXISTS kiqside_hourly(
      tenant text NOT NULL, hour bigint NOT NULL, queue text NOT NULL,
      outcome text NOT NULL, stream text NOT NULL, attempts bigint NOT NULL,
      PRIMARY KEY(tenant,hour,queue,outcome,stream))
    """)

    Repo.query!("CREATE INDEX IF NOT EXISTS kiqside_hourly_expiry ON kiqside_hourly(hour)")
    :ok
  end

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def init(_) do
    if Application.get_env(:kiqside_host, :role) == "web" do
      :ignore
    else
      Process.flag(:trap_exit, true)
      :ets.new(__MODULE__, [:named_table, :public, write_concurrency: true])
      events = for e <- [:stop, :dead, :reschedule], do: [:kiqside, :job, e]
      :telemetry.detach(__MODULE__)
      :ok = :telemetry.attach_many(__MODULE__, events, &__MODULE__.observe/4, nil)
      Process.send_after(self(), :flush, 5000)
      {:ok, {Base.encode16(:crypto.strong_rand_bytes(16)), nil}}
    end
  end

  def observe([_, _, event], _, %{queue: queue}, _) do
    key = {Tenant.prefix(), hour(), queue, Atom.to_string(event)}
    :ets.update_counter(__MODULE__, key, {2, 1}, {key, 0})
  rescue
    ArgumentError -> :ok
  end

  defp hour, do: div(System.system_time(:second), 3600)

  def handle_info(:flush, state) do
    next = flush(state)
    Process.send_after(self(), :flush, 5000)
    {:noreply, next}
  end

  def terminate(_, state) do
    :telemetry.detach(__MODULE__)
    flush(state)
    :ok
  end

  defp flush({stream, cleaned} = state) do
    now = hour()
    snapshot = :ets.tab2list(__MODULE__)

    if snapshot != [] do
      rows =
        for {{tenant, h, q, e}, n} <- snapshot,
            do: %{tenant: tenant, hour: h, queue: q, outcome: e, attempts: n}

      Repo.query!(
        """
        INSERT INTO kiqside_hourly(tenant,hour,queue,outcome,stream,attempts)
        SELECT tenant,hour,queue,outcome,$1,attempts FROM jsonb_to_recordset($2::jsonb)
          AS r(tenant text,hour bigint,queue text,outcome text,attempts bigint)
        ON CONFLICT (tenant,hour,queue,outcome,stream) DO UPDATE SET attempts=excluded.attempts
          WHERE kiqside_hourly.attempts < excluded.attempts
        """,
        [stream, rows]
      )

      for {{_, h, _, _}, _} = row <- snapshot,
          h < now - 1,
          do: :ets.delete_object(__MODULE__, row)
    end

    if cleaned != now, do: Repo.query!("DELETE FROM kiqside_hourly WHERE hour < $1", [now - 2160])
    {stream, now}
  rescue
    _ ->
      Logger.warning("Hourly activity flush failed. Retrying on next interval.")
      state
  end

  def read(days, queue) when days in [1, 7, 30, 90] and is_binary(queue) do
    case Repo.query(
           """
             SELECT hour,sum(attempts)::bigint,sum(CASE WHEN outcome='dead' THEN attempts ELSE 0 END)::bigint
             FROM kiqside_hourly WHERE tenant=$1 AND hour BETWEEN $2 AND $3 AND ($4='' OR queue=$4)
             GROUP BY hour ORDER BY hour
           """,
           [
             Tenant.prefix(),
             if(days == 1, do: hour() - 23, else: (div(hour(), 24) - days + 1) * 24),
             hour(),
             queue
           ]
         ) do
      {:ok, result} -> for [h, n, dead] <- result.rows, do: %{hour: h, attempts: n, dead: dead}
      _ -> :unavailable
    end
  end
end
