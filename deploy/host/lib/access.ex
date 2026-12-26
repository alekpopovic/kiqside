defmodule KiqsideHost.Access do
  import Plug.Conn
  alias KiqsideHost.Repo
  def init(opts), do: opts
  def users, do: Application.fetch_env!(:kiqside_host, :users)

  def configure(accounts) do
    Map.new(accounts, fn {name, account} ->
      true =
        is_binary(name) and byte_size(name) in 1..80 and
          account["role"] in ~w(admin operator viewer)

      pass = credentials(account)

      secret =
        if key = account["totp"] do
          bytes = Base.decode32!(key, padding: false)
          true = byte_size(bytes) >= 20
          bytes
        end

      {name,
       %{
         role: account["role"],
         password: pass,
         totp: secret,
         revision: Base.url_encode64(:crypto.strong_rand_bytes(16))
       }}
    end)
  end

  defp credentials(%{"pbkdf2" => [salt, digest]}) do
    <<salt::binary-size(16)>> = Base.decode16!(salt, case: :mixed)
    <<hash::binary-size(32)>> = Base.decode16!(digest, case: :mixed)
    {salt, hash}
  end

  defp credentials(%{"password" => password})
       when is_binary(password) and byte_size(password) >= 12, do: password

  defp matches?({salt, expected}, password) when is_binary(password) do
    Plug.Crypto.secure_compare(
      expected,
      :crypto.pbkdf2_hmac(:sha256, password, salt, 600_000, 32)
    )
  end

  defp matches?(expected, password), do: Plug.Crypto.secure_compare(expected, password)

  def keys(entries) do
    Enum.map(entries, fn {name, %{"key" => key, "role" => role}} ->
      true = is_binary(key) and byte_size(key) >= 32 and role in ~w(viewer operator)
      {name, key, role}
    end)
  end

  def call(conn, :api) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] ->
        keys = Application.get_env(:kiqside_host, :api_keys, [])

        case Enum.find(keys, fn {_, value, _} -> Plug.Crypto.secure_compare(value, token) end) do
          {name, _, role} -> conn |> assign(:actor, "key:" <> name) |> assign(:role, role)
          _ -> conn |> send_resp(401, "Unauthorized") |> halt()
        end

      _ ->
        login(conn, :api)
    end
  end

  def call(conn, :browser), do: login(conn, :browser)

  defp login(conn, opts) do
    identity =
      case Plug.BasicAuth.parse_basic_auth(conn) do
        {name, password} -> authenticate(name, password, nil)
        _ -> if opts == :browser, do: get_session(conn, "identity")
      end

    case resolve(identity) do
      {name, role} ->
        conn |> assign(:identity, identity) |> assign(:actor, name) |> assign(:role, role)

      _ ->
        conn |> Plug.BasicAuth.request_basic_auth() |> send_resp() |> halt()
    end
  end

  def authenticate(name, password, code) do
    with %{password: pass, totp: secret, revision: rev} <- users()[name],
         true <- matches?(pass, password),
         true <- verify(name, secret, code) do
      [name, rev, System.system_time(:second) + 28800]
    else
      _ -> nil
    end
  end

  defp verify(_, nil, _), do: true

  defp verify(name, secret, code) do
    now = System.system_time(:second)

    NimbleTOTP.valid?(secret, code, time: now) and
      Repo.query!(
        "INSERT INTO kiqside_login(name,period) VALUES ($1,$2) ON CONFLICT(name) DO UPDATE SET period=excluded.period WHERE kiqside_login.period < excluded.period",
        [name, div(now, 30)]
      ).num_rows == 1
  end

  defp resolve([name, rev, expires]) do
    with %{revision: ^rev, role: role} <- users()[name],
         true <- expires > System.system_time(:second),
         do: {name, role}
  end

  defp resolve(_), do: nil
  def live_session(conn), do: %{"identity" => conn.assigns.identity}

  def on_mount(:default, _, session, socket) do
    case resolve(session["identity"]) do
      {name, role} ->
        socket = Phoenix.Component.assign(socket, audit_actor: name, role: role)

        {:cont,
         Phoenix.LiveView.attach_hook(socket, :expiry, :handle_info, fn _, s ->
           if match?({_, _}, resolve(session["identity"])),
             do: {:cont, s},
             else: {:halt, Phoenix.LiveView.redirect(s, to: "/login")}
         end)}

      _ ->
        {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end

  def allowed?(socket, action, nil) do
    case socket.assigns[:role] do
      "admin" ->
        action in ~w(pause resume retry cancel scale move workflow create_queue rate cron_on cron_off drain restart outbox outbox_retry)

      "operator" ->
        action in ~w(pause resume retry cancel move workflow)

      _ ->
        false
    end
  end

  def allowed?(_, _, _), do: false
end

defmodule KiqsideHost.Login do
  use Phoenix.Controller, formats: [:html]

  def form(conn, _) do
    token = Plug.CSRFProtection.get_csrf_token()

    html(conn, """
    <!doctype html><html lang="en"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sign in · Kiqside</title>
    <style>body{font:16px system-ui;color:#12333b;background:#edf5f3}main{max-width:350px;margin:10vh auto;background:white;border-radius:16px;padding:32px}input,button{display:block;box-sizing:border-box;width:100%;font:inherit;padding:12px;margin:6px 0 18px;border:1px solid #c6d5d4;border-radius:8px}button{background:#006859;color:white;cursor:pointer}</style>
    <main><h1>Kiqside</h1><form action="/login" method="post">
    <input type="hidden" name="_csrf_token" value="#{token}">
    <label>Username<input name="username" autocomplete="username" required></label>
    <label>Password<input name="password" type="password" autocomplete="current-password" required></label>
    <label>Verification code (if enabled)<input name="code" inputmode="numeric" autocomplete="one-time-code"></label>
    <button>Sign in</button></form></main></html>
    """)
  end

  def login(conn, params) do
    case KiqsideHost.Access.authenticate(params["username"], params["password"], params["code"]) do
      nil ->
        send_resp(conn, 401, "Sign-in failed")

      identity ->
        conn
        |> configure_session(renew: true)
        |> put_session("identity", identity)
        |> redirect(to: "/")
    end
  end

  def logout(conn, _), do: conn |> configure_session(drop: true) |> redirect(to: "/login")
end
