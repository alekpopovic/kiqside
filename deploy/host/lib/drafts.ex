defmodule KiqsideHost.Drafts do
  @moduledoc "Shared one-hour workflow drafts. Revalidate the editor allowlist on read."
  alias Kiqside.Web.Editor
  alias KiqsideHost.Repo

  def migrate do
    Repo.query!(
      "CREATE TABLE IF NOT EXISTS kiqside_drafts(owner text PRIMARY KEY, draft text NOT NULL, expires timestamptz NOT NULL)"
    )
  end

  def draft(actor, value) do
    key = Jason.encode!([Kiqside.Tenant.current(), actor])
    store(key, value)
  end

  defp store(key, :read) do
    with [[raw]] <-
           Repo.query!("SELECT draft FROM kiqside_drafts WHERE owner=$1 AND expires>now()", [key]).rows,
         {:ok, [id, rows]} when is_binary(id) and is_list(rows) <- Jason.decode(raw),
         {:ok, steps} <- Enum.reduce_while(rows, {:ok, []}, &restore/2) do
      {id, steps}
    else
      _ -> nil
    end
  end

  defp store(key, nil) do
    Repo.query!("DELETE FROM kiqside_drafts WHERE owner=$1", [key])
    :ok
  end

  defp store(key, {id, steps}) do
    rows =
      for {name, worker, args, opts} <- steps do
        %{
          name: name,
          worker: inspect(worker),
          args: Jason.encode!(args),
          parents: opts[:after],
          condition: opts[:condition] || "success",
          approval: if(opts[:await], do: "on")
        }
      end

    Repo.query!(
      "INSERT INTO kiqside_drafts VALUES ($1,$2,now()+interval '1 hour') ON CONFLICT(owner) DO UPDATE SET draft=excluded.draft, expires=excluded.expires",
      [key, Jason.encode!([id, rows])]
    )

    :ok
  end

  defp restore(row, {:ok, steps}) do
    case Editor.add(steps, row) do
      {:ok, _} = result -> {:cont, result}
      :error -> {:halt, :error}
    end
  end
end
