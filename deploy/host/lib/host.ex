defmodule KiqsideHost.Repo do
  use Ecto.Repo, otp_app: :kiqside_host, adapter: Ecto.Adapters.Postgres
end

defmodule KiqsideHost.Probe do
  use Kiqside.Worker
  def perform([id]), do: {:ok, %{"probe" => id}}
  def perform([]), do: :ok
  def perform(_), do: {:discard, :invalid_probe}
end

defmodule KiqsideHost.Layout do
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <.live_title>{assigns[:page_title] || "Kiqside"}</.live_title>
        <link rel="manifest" href="/assets/manifest.webmanifest" />
        <link rel="icon" href="/assets/mark.svg" />
        <script defer src="/assets/phoenix.min.js"></script>
        <script defer src="/assets/phoenix_live_view.min.js"></script>
        <script defer src="/assets/labels.js"></script>
        <script defer src="/assets/designer.js"></script>
        <script defer src="/assets/connect.js"></script>
      </head>
      <body style="margin:0">
      <form id="logout" action="/logout" method="post" hidden>
        <input name="_csrf_token" type="hidden" value={Plug.CSRFProtection.get_csrf_token()}/>
      </form>
      {@inner_content}</body>
    </html>
    """
  end
end

defmodule KiqsideHost.Controller do
  use Phoenix.Controller, formats: [:json]
  alias KiqsideHost.{Probe, Repo}

  defp ready do
    if Application.get_env(:kiqside_host, :role) == "web",
      do: Kiqside.stats(),
      else: Kiqside.health()
  end

  def health(conn, _) do
    with {:ok, _} <- Repo.query("SELECT 1", [], timeout: 2000),
         {:ok, _} <- ready() do
      json(conn, %{status: "ok"})
    else
      _ -> send_resp(conn, 503, "unavailable")
    end
  rescue
    _ -> send_resp(conn, 503, "unavailable")
  end

  def metrics(conn, _) do
    case Kiqside.Metrics.all_tenants() do
      {:ok, text} -> conn |> put_resp_content_type("text/plain") |> send_resp(200, text)
      _ -> send_resp(conn, 503, "unavailable")
    end
  end

  require OpenTelemetry.Tracer

  def create(conn, _) do
    OpenTelemetry.Tracer.with_span "kiqside.submit", %{kind: :producer} do
      submit(conn)
    end
  end

  defp submit(conn) do
    id = Base.url_encode64(:crypto.strong_rand_bytes(12))

    case Ecto.Multi.new() |> Kiqside.Outbox.add(:probe, Probe, [id]) |> Repo.transaction() do
      {:ok, %{probe: job}} ->
        Kiqside.Web.Feed.changed()
        Kiqside.Insights.audit("submit", job.id, "ok", conn.assigns.actor)
        conn |> put_status(202) |> json(%{id: job.id, probe: id})

      _ ->
        send_resp(conn, 503, "unavailable")
    end
  end

  def stats(conn, _), do: answer(conn, Kiqside.stats())
  def workflow(conn, %{"id" => id}), do: answer(conn, Kiqside.Flow.status(id))

  def signal(conn, %{"id" => id, "name" => name}) do
    result = Kiqside.Flow.signal(id, name)
    if result == :ok, do: Kiqside.Web.Feed.changed()

    Kiqside.Insights.audit(
      "signal",
      id,
      if(result == :ok, do: "ok", else: "error"),
      conn.assigns.actor
    )

    answer(conn, result)
  end

  def openapi(conn, _),
    do:
      send_file(
        put_resp_content_type(conn, "application/json"),
        200,
        Application.app_dir(:kiqside_host, "priv/openapi.json")
      )

  defp answer(conn, :ok), do: json(conn, %{status: "ok"})
  defp answer(conn, {:ok, v}), do: json(conn, v)
  defp answer(conn, {:error, :not_found}), do: send_resp(conn, 404, "not found")

  defp answer(conn, {:error, err}) when err in [:unknown_signal, :archived],
    do: send_resp(conn, 409, "signal unavailable")

  defp answer(conn, _), do: send_resp(conn, 503, "unavailable")

  def show(conn, %{"id" => id}) do
    case Kiqside.result(id) do
      {:ok, value} -> json(conn, value)
      {:error, :not_found} -> send_resp(conn, 404, "result unavailable")
      _ -> send_resp(conn, 503, "unavailable")
    end
  end
end

defmodule KiqsideHost.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(KiqsideHost.Throttle, :browser)
    plug(:fetch_session)
    plug(KiqsideHost.Access, :browser)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:put_root_layout, html: {KiqsideHost.Layout, :root})
  end

  pipeline :login do
    plug(KiqsideHost.Throttle, :login)
    plug(:fetch_session)
    plug(Plug.Parsers, parsers: [:urlencoded], length: 8192)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
  end

  scope "/" do
    pipe_through(:login)
    get("/login", KiqsideHost.Login, :form)
    get("/auth/oidc", KiqsideHost.OIDC, :request)
    get("/auth/oidc/callback", KiqsideHost.OIDC, :callback)
    post("/login", KiqsideHost.Login, :login)
    post("/passkeys/challenge", KiqsideHost.Passkeys, :challenge)
    post("/passkeys/finish", KiqsideHost.Passkeys, :finish)
    post("/logout", KiqsideHost.Login, :logout)
  end

  pipeline :api do
    plug(KiqsideHost.Throttle, :api)
    plug(KiqsideHost.Access, :api)
    plug(:require_api_client)
  end

  defp require_api_client(conn, _) do
    if get_req_header(conn, "x-kiqside-client") == ["api"] and
         (conn.method == "GET" or
            (conn.assigns.role != "viewer" and
               not Map.has_key?(KiqsideHost.Access.scopes(), conn.assigns.actor))),
       do: conn,
       else: conn |> send_resp(403, "Forbidden") |> halt()
  end

  get("/health", KiqsideHost.Controller, :health)
  get("/metrics", KiqsideHost.Controller, :metrics)

  scope "/" do
    pipe_through(:api)
    get("/openapi.json", KiqsideHost.Controller, :openapi)
    get("/stats", KiqsideHost.Controller, :stats)
    get("/workflows/:id", KiqsideHost.Controller, :workflow)
    post("/workflows/:id/signals/:name", KiqsideHost.Controller, :signal)
    post("/jobs", KiqsideHost.Controller, :create)
    get("/jobs/:id", KiqsideHost.Controller, :show)
  end

  scope "/" do
    pipe_through(:browser)

    live_session :admin,
      session: {KiqsideHost.Access, :live_session, []},
      on_mount: KiqsideHost.Access do
      live("/", Kiqside.Web)
    end
  end
end

defmodule KiqsideHost.Endpoint do
  use Phoenix.Endpoint, otp_app: :kiqside_host
  @session [store: :cookie, key: "_kiqside", signing_salt: "kiqside-session", same_site: "Lax"]
  socket("/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [:peer_data, session: @session]]
  )

  plug(:restrict_worker)
  plug(:restrict_ip)
  defp restrict_ip(conn, opts), do: KiqsideHost.Access.restrict(conn, opts)

  defp restrict_worker(conn, _) do
    if Application.get_env(:kiqside_host, :role) == "worker" and
         conn.request_path not in ["/metrics", "/health"],
       do: conn |> Plug.Conn.send_resp(404, "Not found") |> Plug.Conn.halt(),
       else: conn
  end

  plug(Plug.Static, at: "/", from: :kiqside_host, only: ~w(dashboard-sw.js))
  plug(Plug.Static, at: "/assets", from: {:kiqside_web, "priv"}, only: ~w(mark.svg))
  plug(Plug.Static, at: "/assets", from: :phoenix, only: ~w(phoenix.min.js))
  plug(Plug.Static, at: "/assets", from: :phoenix_live_view, only: ~w(phoenix_live_view.min.js))

  plug(Plug.Static,
    at: "/assets",
    from: :kiqside_host,
    only: ~w(designer.js labels.js connect.js passkeys.js manifest.webmanifest)
  )

  plug(Plug.Session, @session)
  plug(KiqsideHost.Router)
end

defmodule KiqsideHost.Application do
  use Application
  alias KiqsideHost.{Repo, Endpoint}
  @impl true
  def start(_, _) do
    services =
      if Application.get_env(:kiqside_host, :role) == "web",
        do:
          Enum.map([nil | Kiqside.Config.get(:tenants, [])], fn id ->
            Supervisor.child_spec({Kiqside.Runtime, id}, id: {Kiqside.Runtime, id})
          end),
        else: [{Kiqside.Outbox.Publisher, repo: Repo}]

    children =
      [
        Repo,
        KiqsideHost.Throttle,
        KiqsideHost.JobLogs,
        %{id: :schema, start: {__MODULE__, :bootstrap, []}},
        KiqsideHost.Activity
      ] ++
        services ++
        [
          {Phoenix.PubSub, name: KiqsideHost.PubSub},
          {Kiqside.Web.Feed, KiqsideHost.PubSub},
          Endpoint
        ]

    Supervisor.start_link(children, strategy: :rest_for_one)
  end

  def bootstrap do
    {:ok, :ok} =
      Repo.transaction(fn ->
        Repo.query!("SELECT pg_advisory_xact_lock(138037452)")

        Repo.query!(
          "CREATE TABLE IF NOT EXISTS kiqside_login(name text PRIMARY KEY,period bigint NOT NULL)"
        )

        :ok = KiqsideHost.Accounts.migrate()
        :ok = KiqsideHost.Passkeys.migrate()
        :ok = KiqsideHost.Activity.migrate()
        KiqsideHost.Drafts.migrate()
        :ok = Kiqside.Storage.Schema.migrate(Repo)
        :ok = Kiqside.Outbox.upgrade(Repo)
      end)

    :ignore
  end
end

defmodule KiqsideHost.ErrorView do
  def render(template, _), do: Phoenix.Controller.status_message_from_template(template)
end
