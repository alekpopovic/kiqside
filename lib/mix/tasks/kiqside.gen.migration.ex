defmodule Mix.Tasks.Kiqside.Gen.Migration do
  @moduledoc "Generate the job store and outbox schema. Existing PostgreSQL snapshots also require the offline import described in OPERATIONS.md."
  use Mix.Task
  @shortdoc "Generate a non-destructive Ecto migration for the job store and outbox"
  @impl true
  def run([]) do
    stamp = Calendar.strftime(DateTime.utc_now(), "%Y%m%d%H%M%S")

    Mix.Generator.create_file("priv/repo/migrations/#{stamp}_create_kiqside.exs", """
    defmodule Repo.Migrations.CreateKiqside do
      use Ecto.Migration
      def up do
        execute(Kiqside.Storage.Postgres.ddl())
        execute(Kiqside.Outbox.ddl())
        flush()
        Kiqside.Outbox.upgrade(repo())
      end
      def down, do: raise("Retain existing job data and restore a verified backup manually")
    end
    """)
  end
end
