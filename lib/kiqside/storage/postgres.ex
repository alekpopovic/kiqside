if Code.ensure_loaded?(Ecto.Adapters.SQL) do
  defmodule Kiqside.Storage.Postgres do
    @moduledoc """
    Durable storage for small queues. Execute ddl/0 in a migration and set :repo to a running PostgreSQL Ecto repo.
    Each transition locks one namespace row and writes its JSON snapshot only on changes.
    """
    use Kiqside.Storage.State
    alias Ecto.Adapters.SQL
    alias Kiqside.Storage.State
    @impl true
    def children, do: []

    def ddl,
      do:
        "CREATE TABLE IF NOT EXISTS kiqside_state (namespace text PRIMARY KEY, state jsonb NOT NULL)"

    defp transaction(op) do
      repo = Application.fetch_env!(:kiqside, :repo)
      key = Kiqside.Config.key("")

      case repo.transaction(fn -> transition(repo, key, op) end) do
        {:ok, result} -> result
        error -> error
      end
    rescue
      error in Postgrex.Error -> {:error, {:postgres, error.postgres[:code]}}
      DBConnection.ConnectionError -> {:error, :postgres_unavailable}
      RuntimeError -> {:error, :repo_unavailable}
    catch
      :exit, _ -> {:error, :postgres_unavailable}
    end

    defp transition(repo, key, op) do
      SQL.query!(repo, "INSERT INTO kiqside_state VALUES ($1,$2) ON CONFLICT DO NOTHING", [
        key,
        State.empty()
      ])

      [[state, now]] =
        SQL.query!(
          repo,
          "SELECT state,(extract(epoch FROM clock_timestamp())*1000)::bigint FROM kiqside_state WHERE namespace=$1 FOR UPDATE",
          [key]
        ).rows

      {reply, next} = State.run(state, op, now)

      if next != state,
        do: SQL.query!(repo, "UPDATE kiqside_state SET state=$2 WHERE namespace=$1", [key, next])

      reply
    end
  end
end
