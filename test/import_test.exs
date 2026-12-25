if System.get_env("KIQ_TEST_PG") do
  defmodule ImportTest do
    use ExUnit.Case

    defmodule Repo do
      use Ecto.Repo, otp_app: :kiqside, adapter: Ecto.Adapters.Postgres
    end

    alias Ecto.Adapters.SQL
    alias Kiqside.Storage.Import

    test "offline v3 migration rejects active leases and never restores consumed jobs" do
      start_supervised!({Repo, url: System.fetch_env!("KIQ_TEST_PG"), log: false})
      Kiqside.Tenant.bind("upgrade-#{System.unique_integer([:positive])}-#{System.system_time()}")
      ns = Kiqside.Config.key("")

      SQL.query!(
        Repo,
        "CREATE TABLE IF NOT EXISTS kiqside_state(namespace text PRIMARY KEY,state jsonb NOT NULL)"
      )

      state = %{
        ready: [
          %{id: "a", q: "default", at: 0, raw: "{}"},
          %{id: "b", q: "default", at: 0, waiting: ["a"], raw: "{}"}
        ],
        dead: [],
        paused: ["default"],
        active: %{t: []},
        rates: %{default: [1, 100]},
        unique: %{key: 100},
        results: %{old: ["ack", nil, 100]},
        fence: 500
      }

      SQL.query!(Repo, "INSERT INTO kiqside_state VALUES ($1,$2)", [ns, state])
      assert {:error, :active_leases} = Import.run(Repo)

      SQL.query!(Repo, "UPDATE kiqside_state SET state=$2 WHERE namespace=$1", [
        ns,
        %{state | active: %{}}
      ])

      assert {:ok, :imported} = Import.run(Repo)

      assert [["ready"], ["waiting"]] =
               SQL.query!(Repo, "SELECT state FROM kiqside_jobs WHERE ns=$1 ORDER BY pos", [ns]).rows

      assert 3 = SQL.query!(Repo, "SELECT * FROM kiqside_windows WHERE ns=$1", [ns]).num_rows
      SQL.query!(Repo, "DELETE FROM kiqside_jobs WHERE ns=$1", [ns])
      assert {:ok, :already_imported} = Import.run(Repo)
      assert 0 = SQL.query!(Repo, "SELECT * FROM kiqside_jobs WHERE ns=$1", [ns]).num_rows
    end
  end
end
