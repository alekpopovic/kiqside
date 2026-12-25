if Code.ensure_loaded?(Ecto.Adapters.SQL) do
  defmodule Kiqside.Storage.Import do
    @moduledoc "Offline, transactional import of one PostgreSQL v3 namespace. Stop producers and drain leases first."
    alias Ecto.Adapters.SQL
    alias Kiqside.Storage.Schema

    @spec run(module()) :: {:ok, atom()} | {:error, term()}
    def run(repo) do
      repo.transaction(
        fn ->
          Schema.migrate(repo)
          ns = Kiqside.Config.key("")

          case SQL.query!(repo, "SELECT to_regclass('kiqside_state') IS NOT NULL").rows do
            [[false]] -> :initialized
            _ -> read(repo, ns)
          end
        end,
        timeout: :infinity
      )
    end

    defp read(repo, ns) do
      case SQL.query!(repo, "SELECT state FROM kiqside_state WHERE namespace=$1 FOR UPDATE", [ns]).rows do
        [] -> :initialized
        [[state]] -> copy(repo, ns, state)
      end
    end

    defp copy(repo, ns, state) do
      cond do
        SQL.query!(repo, "SELECT 1 FROM kiqside_meta WHERE ns=$1 AND k='import:v3'", [ns]).num_rows >
            0 ->
          :already_imported

        state["active"] != %{} ->
          repo.rollback(:active_leases)

        occupied?(repo, ns) ->
          repo.rollback(:destination_in_use)

        true ->
          SQL.query!(
            repo,
            "SELECT setval('kiqside_order',greatest(last_value,$1)) FROM kiqside_order",
            [Map.fetch!(state, "fence")]
          )

          for r <- state["ready"], do: insert(repo, ns, r, kind(r))
          for r <- Enum.reverse(state["dead"]), do: insert(repo, ns, r, "dead")

          for {id, [status, value, t]} <- state["results"],
              do:
                SQL.query!(repo, "INSERT INTO kiqside_results VALUES ($1,$2,$3,$4,$5)", [
                  ns,
                  id,
                  status,
                  value,
                  t
                ])

          for q <- state["paused"], do: window(repo, ns, "pause:" <> q, 0, 0)
          for {k, t} <- state["unique"], do: window(repo, ns, "unique:" <> k, t, 0)
          for {q, [n, t]} <- state["rates"], do: window(repo, ns, "rate:" <> q, t, n)
          SQL.query!(repo, "INSERT INTO kiqside_meta VALUES ($1,'import:v3','true')", [ns])
          :imported
      end
    end

    defp occupied?(repo, ns) do
      Enum.any?(~w(jobs results windows counts events meta), fn table ->
        SQL.query!(repo, "SELECT 1 FROM kiqside_#{table} WHERE ns=$1 LIMIT 1", [ns]).num_rows > 0
      end)
    end

    defp kind(%{"waiting" => [_ | _]}), do: "waiting"
    defp kind(%{"at" => 0}), do: "ready"
    defp kind(_), do: "scheduled"

    defp insert(repo, ns, row, state),
      do:
        SQL.query!(
          repo,
          "INSERT INTO kiqside_jobs(ns,id,queue,raw,state,available,waiting) VALUES ($1,$2,$3,$4,$5,$6,$7)",
          [ns, row["id"], row["q"], row["raw"], state, row["at"], row["waiting"] || []]
        )

    defp window(repo, ns, key, t, n),
      do: SQL.query!(repo, "INSERT INTO kiqside_windows VALUES ($1,$2,$3,$4)", [ns, key, t, n])
  end
end
