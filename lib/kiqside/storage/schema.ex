if Code.ensure_loaded?(Ecto.Adapters.SQL) do
  defmodule Kiqside.Storage.Schema do
    @moduledoc "Version 4 PostgreSQL schema. Run during a maintenance window before starting workers."
    alias Ecto.Adapters.SQL

    def ddl do
      """
      DO $ks$
      BEGIN
        PERFORM pg_advisory_xact_lock(138037452);
        CREATE SEQUENCE IF NOT EXISTS kiqside_order;
        CREATE TABLE IF NOT EXISTS kiqside_jobs(
          ns text, id text, queue text NOT NULL, raw text NOT NULL,
          pos bigint NOT NULL DEFAULT nextval('kiqside_order'),
          state text NOT NULL, available bigint NOT NULL DEFAULT 0,
          lease text, expires bigint, waiting text[] NOT NULL DEFAULT '{}',
          PRIMARY KEY(ns,id));
        CREATE TABLE IF NOT EXISTS kiqside_results(
          ns text,id text,status text NOT NULL,output text,expires bigint NOT NULL,PRIMARY KEY(ns,id));
        CREATE TABLE IF NOT EXISTS kiqside_windows(
          ns text,name text,expires bigint NOT NULL,n bigint NOT NULL DEFAULT 0,PRIMARY KEY(ns,name));
        CREATE TABLE IF NOT EXISTS kiqside_events(
          ns text,pos bigserial PRIMARY KEY,entry jsonb NOT NULL);
      CREATE TABLE IF NOT EXISTS kiqside_meta(ns text,k text,v text NOT NULL,PRIMARY KEY(ns,k));
        CREATE TABLE IF NOT EXISTS kiqside_counts(ns text,status text,n bigint NOT NULL,PRIMARY KEY(ns,status));
      CREATE INDEX IF NOT EXISTS kiq_ready ON kiqside_jobs(ns,queue,pos) WHERE state='ready';
      CREATE INDEX IF NOT EXISTS kiq_due ON kiqside_jobs(ns,available) WHERE state='scheduled';
      CREATE INDEX IF NOT EXISTS kiq_active ON kiqside_jobs(ns,expires) WHERE state='active';
      CREATE UNIQUE INDEX IF NOT EXISTS kiq_lease ON kiqside_jobs(ns,lease) WHERE lease IS NOT NULL;
      CREATE INDEX IF NOT EXISTS kiq_dead ON kiqside_jobs(ns,pos DESC) WHERE state='dead';
      CREATE INDEX IF NOT EXISTS kiq_wait ON kiqside_jobs USING gin(waiting);
      CREATE INDEX IF NOT EXISTS kiq_expired ON kiqside_results(ns,expires);
      CREATE INDEX IF NOT EXISTS kiq_history ON kiqside_events(ns,pos DESC);
      END $ks$
      """
    end

    def migrate(repo) do
      SQL.query!(repo, ddl())
      :ok
    end
  end
end
