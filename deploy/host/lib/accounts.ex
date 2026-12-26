defmodule KiqsideHost.Accounts do
  alias KiqsideHost.Repo

  def migrate do
    for sql <- [
          "CREATE TABLE IF NOT EXISTS kiqside_accounts(name text primary key,role text not null,salt bytea not null,digest bytea not null, revision text not null)",
          "CREATE TABLE IF NOT EXISTS kiqside_sessions(id text primary key,name text not null,expiration bigint not null)",
          "CREATE TABLE IF NOT EXISTS kiqside_keys(name text primary key,role text not null,digest bytea not null unique)",
          "ALTER TABLE kiqside_keys ADD COLUMN IF NOT EXISTS expires timestamptz",
          "ALTER TABLE kiqside_accounts ADD COLUMN IF NOT EXISTS factor text",
          "ALTER TABLE kiqside_accounts ADD COLUMN IF NOT EXISTS recovery bytea",
          "ALTER TABLE kiqside_accounts ADD COLUMN IF NOT EXISTS recovery_codes bytea[] NOT NULL DEFAULT '{}'",
          "CREATE TABLE IF NOT EXISTS kiqside_login_failures(name text PRIMARY KEY,n integer NOT NULL,expires timestamptz NOT NULL)",
          "CREATE TABLE IF NOT EXISTS kiqside_limits(bucket text,minute bigint,n integer,primary key(bucket,minute))"
        ],
        do: Repo.query!(sql)

    :ok
  end

  def user(name) when is_binary(name) do
    if Process.whereis(Repo) do
      case Repo.query!(
             "SELECT role,salt,digest,revision,factor FROM kiqside_accounts WHERE name=$1",
             [
               name
             ]
           ).rows do
        [[role, salt, digest, revision, factor]] ->
          case decode_factor(name, factor) do
            {:ok, secret} ->
              %{role: role, password: {salt, digest}, totp: secret, revision: revision}

            _ ->
              nil
          end

        [] ->
          nil
      end
    end
  end

  def user(_), do: nil

  @doc "Replace an active managed credential while preserving its name and role."
  def rotate(name, token) when is_binary(name) and byte_size(token) == 64 do
    case Repo.query!(
           "UPDATE kiqside_keys SET digest=$2,expires=now()+interval '30 days' WHERE name=$1 AND (expires IS NULL OR expires>now())",
           [name, :crypto.hash(:sha256, token)]
         ).num_rows do
      1 -> :ok
      0 -> :inactive
    end
  end

  def key(token) do
    if Process.whereis(Repo) do
      case Repo.query!(
             "SELECT name,role FROM kiqside_keys WHERE digest=$1 AND (expires IS NULL OR expires>now())",
             [
               :crypto.hash(:sha256, token)
             ]
           ).rows do
        [[name, role]] -> {name, token, role}
        [] -> nil
      end
    end
  end

  defp decode_factor(_, nil), do: {:ok, nil}

  defp decode_factor(name, factor) do
    with key when is_binary(key) and byte_size(key) >= 64 <- System.get_env("SECRET_KEY_BASE") do
      Phoenix.Token.decrypt(key, "ks-mfa:" <> name, factor, max_age: :infinity)
    end
  end

  def unlocked?(name) do
    limit = Application.get_env(:kiqside_host, :login_attempts, 10)

    not is_pid(Process.whereis(Repo)) or
      Repo.query!(
        "SELECT 1 FROM kiqside_login_failures WHERE name=$1 AND expires>now() AND n>=$2",
        [name, limit]
      ).num_rows == 0
  end

  def login_result(name, ok) do
    if Process.whereis(Repo) do
      if ok do
        Repo.query!("DELETE FROM kiqside_login_failures WHERE name=$1", [name])
      else
        Repo.query!(
          """
          INSERT INTO kiqside_login_failures AS f VALUES ($1,1,now()+interval '5 minutes')
          ON CONFLICT(name) DO UPDATE SET
          n=CASE WHEN f.expires<=now() THEN 1 ELSE LEAST(1000,f.n+1) END,
          expires=CASE WHEN f.expires<=now() THEN excluded.expires ELSE f.expires END
          """,
          [name]
        )
      end
    end
  end

  defp recovery_codes(input) when is_binary(input) and byte_size(input) <= 400 do
    codes = String.split(input, ~r/[\s,]+/, trim: true)

    if length(codes) <= 10 and Enum.uniq(codes) == codes and
         Enum.all?(codes, &Regex.match?(~r/\A[0-9a-fA-F]{32}\z/, &1)),
       do: {:ok, Enum.map(codes, &:crypto.hash(:sha256, &1))},
       else: :invalid
  end

  defp recovery_codes(_), do: :invalid

  def recover(name, code) when is_binary(code) and byte_size(code) == 32 do
    Repo.query!(
      "UPDATE kiqside_accounts SET recovery=NULL,recovery_codes=array_remove(recovery_codes,$2) WHERE name=$1 AND factor IS NOT NULL AND (recovery=$2 OR $2=ANY(recovery_codes))",
      [name, :crypto.hash(:sha256, code)]
    ).num_rows == 1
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
      users:
        Repo.query!(
          "SELECT name,role,factor IS NOT NULL FROM kiqside_accounts ORDER BY name LIMIT 200"
        ).rows,
      sessions:
        Repo.query!(
          "SELECT id,name,expiration FROM kiqside_sessions WHERE expiration>extract(epoch from now()) ORDER BY expiration DESC LIMIT 200"
        ).rows,
      keys:
        Repo.query!("SELECT name,role,expires::text FROM kiqside_keys ORDER BY name LIMIT 200").rows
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

  defp apply_change("factor", name, %{"secret" => encoded, "code" => code} = params)
       when is_binary(encoded) and byte_size(encoded) == 32 and is_binary(code) do
    with key when is_binary(key) and byte_size(key) >= 64 <- System.get_env("SECRET_KEY_BASE"),
         {:ok, secret} <- Base.decode32(encoded, padding: false),
         true <- NimbleTOTP.valid?(secret, code),
         {:ok, digests} <- recovery_codes(params["recovery_code"] || ""),
         factor = Phoenix.Token.encrypt(key, "ks-mfa:" <> name, secret),
         %{num_rows: 1} <-
           Repo.query!(
             "UPDATE kiqside_accounts SET factor=$1, revision=$2, recovery=NULL,recovery_codes=$4 WHERE name=$3",
             [
               factor,
               random(),
               name,
               digests
             ]
           ) do
      Repo.query!("DELETE FROM kiqside_sessions WHERE name=$1", [name])
      "MFA enabled"
    else
      _ -> "Check managed user, stable SECRET_KEY_BASE, secret and verification code"
    end
  end

  defp apply_change("user", name, %{"role" => role, "password" => pass})
       when role in ~w(operator viewer) and is_binary(pass) and byte_size(pass) in 12..512 do
    salt = :crypto.strong_rand_bytes(16)
    digest = :crypto.pbkdf2_hmac(:sha256, pass, salt, 600_000, 32)

    Repo.query!(
      "INSERT INTO kiqside_accounts(name,role,salt,digest,revision) VALUES($1,$2,$3,$4,$5) ON CONFLICT(name) DO UPDATE SET role=$2,salt=$3,digest=$4,revision=$5",
      [name, role, salt, digest, random()]
    )

    Repo.query!("DELETE FROM kiqside_sessions WHERE name=$1", [name])
    "User saved"
  end

  defp apply_change("delete", name, _) do
    {:ok, _} =
      Repo.transaction(fn ->
        Repo.query!("DELETE FROM kiqside_login_failures WHERE name=$1", [name])
        Repo.query!("DELETE FROM kiqside_accounts WHERE name=$1", [name])
        Repo.query!("DELETE FROM kiqside_sessions WHERE name=$1", [name])
        Repo.query!("DELETE FROM kiqside_drafts WHERE (owner::jsonb ->> 1)=$1", [name])
      end)

    "User removed"
  end

  defp apply_change("key", name, %{"role" => role, "token" => token} = params)
       when role in ~w(operator viewer) and is_binary(token) and byte_size(token) in 32..512 do
    days = Map.get(%{"1" => 1, "7" => 7, "30" => 30, "90" => 90}, params["days"], 30)

    case Repo.query(
           "INSERT INTO kiqside_keys(name,role,digest,expires) VALUES($1,$2,$3,now()+$4::integer*interval '1 day') ON CONFLICT(name) DO UPDATE SET role=$2,digest=$3,expires=excluded.expires",
           [name, role, :crypto.hash(:sha256, token), days]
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
