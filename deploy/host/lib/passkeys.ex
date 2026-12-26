defmodule KiqsideHost.Passkeys do
  @moduledoc "Opt-in discoverable WebAuthn credentials for managed accounts."
  use Phoenix.Controller, formats: [:json]
  alias KiqsideHost.{Access, Accounts, Repo}
  def origin, do: Application.get_env(:kiqside_host, :passkey_origin)

  def migrate do
    Repo.query!(
      "CREATE TABLE IF NOT EXISTS kiqside_passkeys(name text PRIMARY KEY REFERENCES kiqside_accounts(name) ON DELETE CASCADE, revision text NOT NULL, credential bytea UNIQUE NOT NULL, public_key bytea NOT NULL, counter bigint NOT NULL)"
    )

    Repo.query!(
      "CREATE TABLE IF NOT EXISTS kiqside_challenges(nonce text PRIMARY KEY, challenge bytea, kind text, name text, revision text, expires timestamptz)"
    )

    :ok
  end

  def challenge(conn, %{"kind" => kind} = params) when kind in ["register", "login"] do
    with origin when is_binary(origin) <- origin(),
         {:ok, name, revision} <- authorize(kind, params) do
      nonce = encode(:crypto.strong_rand_bytes(32))
      bytes = :crypto.strong_rand_bytes(32)
      Repo.query!("DELETE FROM kiqside_challenges WHERE expires<=now()")

      Repo.query!(
        "INSERT INTO kiqside_challenges VALUES($1,$2,$3,$4,$5,now()+interval '90 seconds')",
        [nonce, bytes, kind, name, revision]
      )

      conn
      |> put_session("pk_nonce", nonce)
      |> put_resp_header("cache-control", "no-store")
      |> json(%{
        challenge: encode(bytes),
        rp: URI.parse(origin).host,
        user: if(name, do: encode(handle(name, revision)))
      })
    else
      _ -> reject(conn)
    end
  end

  def challenge(conn, _), do: reject(conn)

  defp authorize("login", _), do: {:ok, nil, nil}

  defp authorize("register", %{"username" => name, "password" => password} = p)
       when is_binary(name) do
    with false <- Map.has_key?(Access.users(), name),
         [^name, revision, _] <- Access.authenticate(name, password, p["code"]),
         %{revision: ^revision} <- Accounts.user(name) do
      {:ok, name, revision}
    else
      _ -> :denied
    end
  end

  defp authorize(_, _), do: :denied

  def finish(conn, params) do
    with origin when is_binary(origin) <- origin(),
         nonce when is_binary(nonce) <- get_session(conn, "pk_nonce"),
         [[bytes, kind, name, rev]] <-
           Repo.query!(
             "DELETE FROM kiqside_challenges WHERE nonce=$1 AND expires>now() RETURNING challenge,kind,name,revision",
             [nonce]
           ).rows,
         opts = [
           bytes: bytes,
           origin: origin,
           rp_id: :auto,
           user_verification: "required",
           allowed_cose_algs: [-7]
         ],
         {:ok, user, revision} <- verify(kind, name, rev, params, opts),
         %{revision: ^revision} <- Accounts.user(user),
         false <- Map.has_key?(Access.users(), user) do
      Kiqside.Insights.audit("passkey", kind, "ok", user)

      identity =
        Accounts.issue([user, revision, System.system_time(:second) + Access.session_seconds()])

      conn
      |> configure_session(renew: true)
      |> delete_session("pk_nonce")
      |> put_session("identity", identity)
      |> json(%{ok: true})
    else
      _ -> reject(conn)
    end
  rescue
    _ -> reject(conn)
  end

  defp verify("register", name, rev, p, opts) do
    with {:ok, {data, _}} <-
           Wax.register(
             decode(p["object"]),
             decode(p["client"]),
             Wax.new_registration_challenge(opts)
           ),
         %{credential_id: id, credential_public_key: key} <- data.attested_credential_data,
         %{num_rows: 1} <-
           Repo.query!(
             """
             INSERT INTO kiqside_passkeys(name,revision,credential,public_key,counter)
             SELECT name,revision,$3,$4,$5 FROM kiqside_accounts WHERE name=$1 AND revision=$2
             ON CONFLICT(name) DO UPDATE SET revision=$2,credential=$3,public_key=$4,counter=$5
             """,
             [name, rev, id, :erlang.term_to_binary(key), data.sign_count]
           ) do
      {:ok, name, rev}
    end
  end

  defp verify("login", _, _, p, opts) do
    id = decode(p["id"])

    with [[name, rev, raw]] <-
           Repo.query!(
             "SELECT name,revision,public_key FROM kiqside_passkeys WHERE credential=$1",
             [id]
           ).rows,
         true <- handle(name, rev) == decode(p["user"]),
         challenge = Wax.new_authentication_challenge(opts),
         {:ok, data} <-
           Wax.authenticate(
             id,
             decode(p["data"]),
             decode(p["signature"]),
             decode(p["client"]),
             challenge,
             [{id, :erlang.binary_to_term(raw, [:safe])}]
           ),
         %{num_rows: 1} <-
           Repo.query!(
             "UPDATE kiqside_passkeys SET counter=$1 WHERE credential=$2 AND revision=$3 AND (counter<$1 OR (counter=0 AND $1=0))",
             [data.sign_count, id, rev]
           ) do
      {:ok, name, rev}
    end
  end

  defp handle(name, rev), do: :crypto.hash(:sha256, [name, 0, rev])
  defp encode(x), do: Base.url_encode64(x, padding: false)
  defp decode(x), do: Base.url_decode64!(x, padding: false)

  defp reject(conn) do
    Kiqside.Insights.audit("passkey", "browser", "denied", "anonymous")
    send_resp(conn, 401, "Passkey unavailable")
  end
end
