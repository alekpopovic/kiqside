defmodule KiqsideHost.OIDC do
  use Phoenix.Controller, formats: [:html]
  alias Assent.Strategy.OIDC

  def settings do
    if config = Application.get_env(:kiqside_host, :oidc) do
      opts = [
        ssl: [cacerts: :public_key.cacerts_get(), verify: :verify_peer],
        timeout: 10000,
        connect_timeout: 3000,
        autoredirect: false
      ]

      Keyword.put(config, :http_adapter, {Assent.HTTPAdapter.Httpc, opts})
    end
  end

  def identity("oidc:" <> sub) do
    if config = settings() do
      if role = config[:subjects][sub], do: %{revision: config[:revision], role: role}
    end
  end

  def identity(_), do: nil

  def request(conn, _) do
    with config when is_list(config) <- settings(),
         {:ok, %{url: url, session_params: params}} <-
           OIDC.authorize_url(
             Keyword.put(
               config,
               :nonce,
               Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
             )
           ) do
      conn
      |> put_session(:oidc, {params, System.system_time(:second) + 300})
      |> redirect(external: url)
    else
      _ -> send_resp(conn, 403, "Single sign-on unavailable")
    end
  end

  def callback(conn, params) do
    saved = get_session(conn, :oidc)
    conn = delete_session(conn, :oidc)
    now = System.system_time(:second)

    with config when is_list(config) <- settings(),
         {session, expiry} when expiry > now <- saved,
         {:ok, %{user: %{"sub" => sub}}} when is_binary(sub) <-
           OIDC.callback(Keyword.put(config, :session_params, session), params),
         name = "oidc:" <> sub,
         %{revision: rev} <- identity(name) do
      conn
      |> configure_session(renew: true)
      |> put_session(
        "identity",
        KiqsideHost.Accounts.issue([name, rev, now + KiqsideHost.Access.session_seconds()])
      )
      |> redirect(to: "/")
    else
      _ -> send_resp(conn, 403, "Sign-in denied")
    end
  end
end
