defmodule KiqsideHost.Accounts do
  alias KiqsideHost.Repo

  def migrate do
    for sql <- [
          "CREATE TABLE IF NOT EXISTS kiqside_accounts(name text primary key,role text not null,salt bytea not null,digest bytea not null, revision text not null)",
          "CREATE TABLE IF NOT EXISTS kiqside_sessions(id text primary key,name text not null,expiration bigint not null)",
          "CREATE TABLE IF NOT EXISTS kiqside_keys(name text primary key,role text not null,digest bytea not null unique)",
          "CREATE TABLE IF NOT EXISTS kiqside_limits(bucket text,minute bigint,n integer,primary key(bucket,minute))"
        ],
        do: Repo.query!(sql)

    :ok
  end

  def user(name) when is_binary(name) do
    if Process.whereis(Repo) do
      case Repo.query!("SELECT role,salt,digest,revision FROM kiqside_accounts WHERE name=$1", [
             name
           ]).rows do
        [[role, salt, digest, revision]] ->
          %{role: role, password: {salt, digest}, totp: nil, revision: revision}

        [] ->
          nil
      end
    end
  end

  def user(_), do: nil

  def key(token) do
    if Process.whereis(Repo) do
      case Repo.query!("SELECT name,role FROM kiqside_keys WHERE digest=$1", [
             :crypto.hash(:sha256, token)
           ]).rows do
        [[name, role]] -> {name, token, role}
        [] -> nil
      end
    end
  end

  defp random, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

  def issue([name, revision, expires]) do
    id = random()
    Repo.query!("DELETE FROM kiqside_sessions WHERE expiration <= extract(epoch from now())")
    Repo.query!("INSERT INTO kiqside_sessions VALUES($1,$2,$3)", [id, name, expires])
    [name, revision, expires, id]
  end

  def valid?(name, id),
    do:
      Repo.query!(
        "SELECT 1 FROM kiqside_sessions WHERE name=$1 AND id=$2 AND expiration>extract(epoch from now())",
        [name, id]
      ).num_rows == 1

  def revoke([_, _, _, id]), do: Repo.query!("DELETE FROM kiqside_sessions WHERE id=$1", [id])
  def revoke(_), do: :ok

  def list do
    %{
      users: Repo.query!("SELECT name,role FROM kiqside_accounts ORDER BY name LIMIT 200").rows,
      sessions:
        Repo.query!(
          "SELECT id,name,expiration FROM kiqside_sessions WHERE expiration>extract(epoch from now()) ORDER BY expiration DESC LIMIT 200"
        ).rows,
      keys: Repo.query!("SELECT name,role FROM kiqside_keys ORDER BY name LIMIT 200").rows
    }
  end

  def change(%{"action" => "revoke", "id" => id}) when is_binary(id) do
    revoke([nil, nil, nil, id])
    "Session revoked"
  end

  def change(%{"action" => op, "name" => name} = params) when is_binary(name) do
    if Regex.match?(~r/\A[a-zA-Z0-9_.-]{1,64}\z/, name) and
         !Map.has_key?(KiqsideHost.Access.users(), name) and
         !Enum.any?(Application.get_env(:kiqside_host, :api_keys, []), &(elem(&1, 0) == name)) do
      apply_change(op, name, params)
    else
      "Invalid or reserved name"
    end
  end

  def change(_), do: "Invalid request"

  defp apply_change("user", name, %{"role" => role, "password" => pass})
       when role in ~w(operator viewer) and is_binary(pass) and byte_size(pass) in 12..512 do
    salt = :crypto.strong_rand_bytes(16)
    digest = :crypto.pbkdf2_hmac(:sha256, pass, salt, 600_000, 32)

    Repo.query!(
      "INSERT INTO kiqside_accounts VALUES($1,$2,$3,$4,$5) ON CONFLICT(name) DO UPDATE SET role=$2,salt=$3,digest=$4,revision=$5",
      [name, role, salt, digest, random()]
    )

    Repo.query!("DELETE FROM kiqside_sessions WHERE name=$1", [name])
    "User saved"
  end

  defp apply_change("delete", name, _) do
    Repo.query!("DELETE FROM kiqside_accounts WHERE name=$1", [name])
    Repo.query!("DELETE FROM kiqside_sessions WHERE name=$1", [name])
    "User removed"
  end

  defp apply_change("key", name, %{"role" => role, "token" => token})
       when role in ~w(operator viewer) and is_binary(token) and byte_size(token) in 32..512 do
    case Repo.query(
           "INSERT INTO kiqside_keys VALUES($1,$2,$3) ON CONFLICT(name) DO UPDATE SET role=$2,digest=$3",
           [name, role, :crypto.hash(:sha256, token)]
         ) do
      {:ok, _} -> "API key saved"
      _ -> "Cannot save key"
    end
  end

  defp apply_change("drop", name, _) do
    Repo.query!("DELETE FROM kiqside_keys WHERE name=$1", [name])
    "API key revoked"
  end

  defp apply_change(_, _, _), do: "Check credentials and role"
end
