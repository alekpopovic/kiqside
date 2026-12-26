defmodule KiqsideHost.Access do
  import Plug.Conn
  alias KiqsideHost.Repo
  def init(opts), do: opts
  def users, do: Application.fetch_env!(:kiqside_host, :users)

  defp user("oidc:" <> _), do: nil
  defp user(name), do: users()[name] || KiqsideHost.Accounts.user(name)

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

        case Enum.find(keys, fn {_, value, _} -> Plug.Crypto.secure_compare(value, token) end) ||
               KiqsideHost.Accounts.key(token) do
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

  def session_seconds, do: Application.get_env(:kiqside_host, :session_seconds, 28_800)

  def network!(entry) do
    [address | mask] = String.split(String.trim(entry), "/", parts: 2)
    {:ok, ip} = :inet.parse_strict_address(String.to_charlist(address))
    bits = if tuple_size(ip) == 4, do: 32, else: 128
    prefix = if mask == [], do: bits, else: String.to_integer(hd(mask))
    true = prefix in 0..bits
    {ip, prefix}
  end

  defp contains?({network, prefix}, ip)
       when is_tuple(network) and is_tuple(ip) and tuple_size(network) == tuple_size(ip) do
    <<left::bits-size(^prefix), _::bits>> = packed(network)
    <<right::bits-size(^prefix), _::bits>> = packed(ip)
    left == right
  end

  defp contains?(network, ip), do: network == ip

  defp packed(ip) do
    width = if tuple_size(ip) == 4, do: 8, else: 16
    for part <- Tuple.to_list(ip), into: <<>>, do: <<part::size(width)>>
  end

  def allowed_ip?(ip) do
    allowed = Application.get_env(:kiqside_host, :allowed_ips, [])
    allowed == [] or Enum.any?(allowed, &contains?(&1, ip))
  end

  def restrict(conn, _) do
    if conn.request_path == "/health" or allowed_ip?(conn.remote_ip),
      do: conn,
      else: conn |> send_resp(403, "Forbidden") |> halt()
  end

  def authenticate(name, password, code) when is_binary(name) and is_binary(password) do
    with %{password: pass, totp: secret, revision: rev} <- user(name),
         true <- KiqsideHost.Accounts.unlocked?(name),
         true <- matches?(pass, password),
         true <- verify(name, secret, code) do
      KiqsideHost.Accounts.login_result(name, true)
      [name, rev, System.system_time(:second) + session_seconds()]
    else
      false ->
        KiqsideHost.Accounts.login_result(name, false)
        nil

      _ ->
        nil
    end
  end

  def authenticate(_, _, _), do: nil

  defp verify(_, nil, _), do: true

  defp verify(name, _, code) when is_binary(code) and byte_size(code) == 32 do
    not Map.has_key?(users(), name) and KiqsideHost.Accounts.recover(name, code)
  end

  defp verify(_, _, code) when not is_binary(code), do: false

  defp verify(name, secret, code) do
    now = System.system_time(:second)

    NimbleTOTP.valid?(secret, code, time: now) and
      Repo.query!(
        "INSERT INTO kiqside_login(name,period) VALUES ($1,$2) ON CONFLICT(name) DO UPDATE SET period=excluded.period WHERE kiqside_login.period < excluded.period",
        [name, div(now, 30)]
      ).num_rows == 1
  end

  defp resolve([name, rev, expires]) do
    with %{revision: ^rev, role: role} <- KiqsideHost.OIDC.identity(name) || user(name),
         true <- expires > System.system_time(:second),
         do: {name, role}
  end

  defp resolve([name, revision, expires, id]) do
    if KiqsideHost.Accounts.valid?(name, id), do: resolve([name, revision, expires])
  end

  defp resolve(_), do: nil
  def live_session(conn), do: %{"identity" => conn.assigns.identity}

  def on_mount(:default, _, session, socket) do
    peer = Phoenix.LiveView.get_connect_info(socket, :peer_data)

    case allowed_ip?(peer && peer.address) && resolve(session["identity"]) do
      {name, role} ->
        socket =
          Phoenix.Component.assign(socket, audit_actor: name, role: role, logout_form: "logout")

        socket =
          Phoenix.LiveView.attach_hook(socket, :session_check, :handle_event, fn _, _, s ->
            if resolve(session["identity"]) == {name, role},
              do: {:cont, s},
              else: {:halt, Phoenix.LiveView.redirect(s, to: "/login")}
          end)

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

  def scopes do
    case Application.get_env(:kiqside_host, :scopes, %{}) do
      rules when is_map(rules) -> rules
      _ -> %{}
    end
  end

  def allowed?(socket, action, tenant) do
    scope = scopes()[socket.assigns[:audit_actor]] || %{}
    member = is_nil(tenant) or tenant in Map.get(scope, "tenants", [])

    cond do
      not member -> false
      action == "tenant" -> not is_nil(tenant)
      tenant != nil and action in ~w(accounts outbox outbox_retry) -> false
      Map.has_key?(scope, "queues") and action not in ~w(pause resume rate scale) -> false
      true -> role_allows?(socket, action) and action in Map.get(scope, "actions", [action])
    end
  end

  def allowed_targets?(socket, action, tenant, ids) do
    scope = scopes()[socket.assigns[:audit_actor]] || %{}

    allowed?(socket, action, tenant) and
      Enum.all?(ids, &(&1 in Map.get(scope, "queues", ids)))
  end

  defp role_allows?(socket, action) do
    case socket.assigns[:role] do
      "admin" ->
        action in ~w(pause resume retry cancel stop_job alert_depth scale move workflow create_queue rate cron_write cron_on cron_off drain restart outbox outbox_retry audit accounts)

      "operator" ->
        action in ~w(pause resume retry cancel move workflow)

      _ ->
        false
    end
  end
end

defmodule KiqsideHost.Login do
  use Phoenix.Controller, formats: [:html]

  def form(conn, _) do
    token = Plug.CSRFProtection.get_csrf_token()

    passkeys =
      if KiqsideHost.Passkeys.origin(),
        do:
          ~s(<button type="button" data-passkey="login">Sign in with a passkey</button><button type="button" data-passkey="register">Register passkey with credentials above</button><script src="/assets/passkeys.js" defer></script>),
        else: ""

    html(conn, """
    <!doctype html><html lang="en"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sign in · Kiqside</title>
    <link rel="icon" href="/assets/mark.svg"><script src="/assets/labels.js" defer></script>
    <style>
    *{box-sizing:border-box}
    body{margin:0;font:15px system-ui;color:#191a33;background:radial-gradient(ellipse at 15% 0,#38316c,transparent 60%),#131429;display:grid;place-items:center;min-height:100vh;padding:16px}
    main{width:min(100%,408px);background:white;border-radius:22px;padding:clamp(20px,6vw,40px);box-shadow:0 20px 80px #0003}
    header{display:flex;align-items:center;gap:12px;font-size:26px;font-weight:750;letter-spacing:-1px}
    h1{font-size:18px;margin:32px 0 24px}
    label{color:#555b76;font-weight:500;font-size:14px}
    input,button{display:block;width:100%;font:inherit;padding:13px;margin:7px 0 18px;border:1px solid #d4d7e5;border-radius:9px;outline-color:#6846ed}
    button{background:#6846ed;color:white;cursor:pointer;font-weight:600;margin:28px 0 0}
    </style>
    <main><header><img src="/assets/mark.svg" width="42" height="42" alt="">Kiqside</header>
    <label style="display:block;margin-top:16px"><span>Language</span>
      <select id="login-language"><option value="en">English</option><option value="sr">Srpski</option><option value="hr">Hrvatski</option></select>
    </label>
    <h1>Sign in to your dashboard</h1>
    <p role="alert">#{if conn.status == 401, do: "Sign-in failed. Check your credentials.", else: ""}</p>
    <form action="/login" method="post">
    <input type="hidden" name="_csrf_token" value="#{token}">
    <label><span>Username</span><input name="username" autocomplete="username" required></label>
    <label><span>Password</span><input name="password" type="password" autocomplete="current-password" required></label>
    <label><span>Verification or recovery code (if enabled)</span><input name="code" type="password" autocomplete="one-time-code"></label>
    <button>Sign in</button></form>#{passkeys}#{if KiqsideHost.OIDC.settings(), do: ~s(<a href="/auth/oidc">Single sign-on</a>), else: ""}</main></html>
    """)
  end

  def login(conn, params) do
    result =
      KiqsideHost.Access.authenticate(params["username"], params["password"], params["code"])

    Kiqside.Insights.audit(
      "login",
      "browser",
      if(result, do: "success", else: "denied"),
      if(result, do: hd(result), else: "anonymous")
    )

    case result do
      nil ->
        form(put_status(conn, 401), %{})

      identity ->
        conn
        |> configure_session(renew: true)
        |> put_session("identity", KiqsideHost.Accounts.issue(identity))
        |> redirect(to: "/")
    end
  end

  def logout(conn, _) do
    KiqsideHost.Accounts.revoke(get_session(conn, "identity"))
    conn |> configure_session(drop: true) |> redirect(to: "/login")
  end
end
