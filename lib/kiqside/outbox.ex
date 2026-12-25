if Code.ensure_loaded?(Ecto.Multi) do
  defmodule Kiqside.Outbox do
    @moduledoc """
    PostgreSQL outbox for Ecto.Multi. Run ddl/0 in a migration, then periodically
    run flush/2 after transactions commit. Each delivery ID is deduplicated for seven days.
    """
    alias Ecto.Adapters.SQL
    alias Ecto.Multi
    alias Kiqside.Job

    @columns [
      "attempts integer NOT NULL DEFAULT 0",
      "last_error text",
      "available_at timestamptz NOT NULL DEFAULT now()",
      "inserted_at timestamptz NOT NULL DEFAULT now()",
      "failed_at timestamptz",
      "published_at timestamptz"
    ]
    def upgrade(repo) do
      SQL.query!(repo, ddl())

      SQL.query!(
        repo,
        "ALTER TABLE kiqside_outbox " <>
          Enum.map_join(@columns, ", ", &("ADD COLUMN IF NOT EXISTS " <> &1))
      )

      SQL.query!(
        repo,
        "CREATE INDEX IF NOT EXISTS kiqside_outbox_ready ON kiqside_outbox(namespace,available_at,seq) WHERE published_at IS NULL AND failed_at IS NULL"
      )

      :ok
    end

    def ddl,
      do:
        "CREATE TABLE IF NOT EXISTS kiqside_outbox (seq bigserial PRIMARY KEY, namespace text NOT NULL, payload text NOT NULL, #{Enum.join(@columns, ", ")})"

    def add(multi, name, worker, args, opts \\ []) do
      Multi.run(multi, name, fn repo, _ ->
        with {:ok, job} <- Job.build(worker, args, opts),
             {:ok, raw} <- Kiqside.Codec.encode(job),
             {:ok, _} <-
               SQL.query(repo, "INSERT INTO kiqside_outbox(namespace,payload) VALUES ($1,$2)", [
                 Kiqside.Config.key(""),
                 raw
               ]) do
          {:ok, job}
        end
      end)
    end

    def flush(repo, limit \\ 100) when limit in 1..1000 do
      repo.transaction(fn ->
        rows =
          SQL.query!(
            repo,
            "SELECT seq,payload FROM kiqside_outbox WHERE namespace=$1 AND available_at<=now() AND failed_at IS NULL AND published_at IS NULL ORDER BY seq LIMIT $2 FOR UPDATE SKIP LOCKED",
            [Kiqside.Config.key(""), limit]
          ).rows

        Enum.count(rows, &deliver(repo, &1))
      end)
    end

    @doc "Delete at most 1000 confirmed deliveries older than the configured retention."
    def prune(repo, seconds) when is_integer(seconds) and seconds > 0 do
      with {:ok, r} <-
             SQL.query(
               repo,
               """
               DELETE FROM kiqside_outbox WHERE seq IN (
                 SELECT seq FROM kiqside_outbox WHERE namespace=$1
                 AND published_at < now()-interval '1 second' * $2::bigint
                 ORDER BY published_at LIMIT 1000 FOR UPDATE SKIP LOCKED)
               """,
               [Kiqside.Config.key(""), seconds]
             ),
           do: {:ok, r.num_rows}
    end

    def list(repo) do
      with {:ok, r} <-
             SQL.query(
               repo,
               "SELECT seq,attempts,last_error,failed_at IS NOT NULL FROM kiqside_outbox WHERE namespace=$1 AND published_at IS NULL ORDER BY seq LIMIT 100",
               [Kiqside.Config.key("")]
             ),
           do: {:ok, r.rows}
    end

    def retry(repo, seq) when is_integer(seq) do
      with {:ok, r} <-
             SQL.query(
               repo,
               "UPDATE kiqside_outbox SET failed_at=NULL,available_at=now(),attempts=0,last_error=NULL WHERE namespace=$1 AND seq=$2 AND published_at IS NULL AND failed_at IS NOT NULL",
               [Kiqside.Config.key(""), seq]
             ),
           do: {:ok, r.num_rows}
    end

    defp deliver(repo, [seq, payload]) do
      with {:ok, job} <- Job.decode(payload), :ok <- Kiqside.Client.publish_outbox(job) do
        SQL.query!(
          repo,
          "UPDATE kiqside_outbox SET published_at=now(),last_error=NULL WHERE seq=$1",
          [seq]
        )

        true
      else
        {:error, reason} ->
          error = if is_atom(reason), do: Atom.to_string(reason), else: "delivery_failed"

          SQL.query!(
            repo,
            """
            UPDATE kiqside_outbox SET attempts=attempts+1,last_error=$2,
              available_at=now()+interval '1 second'*power(2,least(attempts,10)),
              failed_at=CASE WHEN attempts>=9 OR $2='invalid_job' THEN now() END WHERE seq=$1
            """,
            [seq, error]
          )

          false
      end
    end
  end
end

if Code.ensure_loaded?(Ecto.Multi) do
  defmodule Kiqside.Outbox.Publisher do
    @moduledoc "Start under the host supervisor after its Repo. Use one publisher per tenant."
    use GenServer
    def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
    @impl true
    def init(opts) do
      tenant = opts[:tenant]
      if tenant && tenant not in Kiqside.Config.get(:tenants, []), do: raise(ArgumentError)
      Kiqside.Tenant.bind(tenant)
      {:ok, {Keyword.fetch!(opts, :repo), Keyword.get(opts, :interval, 1000)}, 0}
    end

    @impl true
    def handle_info(:timeout, {repo, interval} = state) do
      now = System.monotonic_time(:second)

      if now >= Process.get(:next_cleanup, now) do
        Kiqside.Outbox.prune(repo, Kiqside.Config.get(:outbox_retention, 604_800))
        Process.put(:next_cleanup, now + 3600)
      end

      count = publish(repo)
      {:noreply, state, if(count == 100, do: 0, else: interval)}
    end

    defp publish(repo) do
      case Kiqside.Outbox.flush(repo) do
        {:ok, n} -> n
        _ -> 0
      end
    rescue
      _ -> :telemetry.execute([:kiqside, :outbox, :error], %{count: 1}, %{})
    end
  end
end
