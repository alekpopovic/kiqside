if Code.ensure_loaded?(Ecto.Multi) do
  defmodule Kiqside.Outbox do
    @moduledoc """
    PostgreSQL outbox for Ecto.Multi. Run ddl/0 in a migration, then periodically
    run flush/2 after transactions commit. Each delivery ID is deduplicated for seven days.
    """
    alias Ecto.Adapters.SQL
    alias Ecto.Multi
    alias Kiqside.Job

    def ddl,
      do:
        "CREATE TABLE IF NOT EXISTS kiqside_outbox (seq bigserial PRIMARY KEY, namespace text NOT NULL, payload text NOT NULL)"

    def add(multi, name, worker, args, opts \\ []) do
      Multi.run(multi, name, fn repo, _ ->
        with {:ok, job} <- Job.build(worker, args, opts),
             {:ok, raw} <- Jason.encode(job),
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
            "SELECT seq,payload FROM kiqside_outbox WHERE namespace=$1 ORDER BY seq LIMIT $2 FOR UPDATE SKIP LOCKED",
            [Kiqside.Config.key(""), limit]
          ).rows

        Enum.each(rows, &deliver(repo, &1))
        length(rows)
      end)
    end

    defp deliver(repo, [seq, payload]) do
      with {:ok, job} <- Job.decode(payload), :ok <- Kiqside.Client.publish_outbox(job) do
        SQL.query!(repo, "DELETE FROM kiqside_outbox WHERE seq=$1", [seq])
      else
        {:error, reason} -> repo.rollback(reason)
      end
    end
  end
end
