defmodule KiqsideHost.Repo do
  use Ecto.Repo, otp_app: :kiqside_host, adapter: Ecto.Adapters.Postgres
end

defmodule KiqsideHost.Probe do
  use Kiqside.Worker
  def perform([id]), do: {:ok, %{"probe" => id}}
  def perform([]), do: :ok
  def perform(_), do: {:discard, :invalid_probe}
end

defmodule KiqsideHost.Access do
  def init(opts), do: opts

  def call(conn, _),
    do:
      Plug.BasicAuth.basic_auth(conn,
        username: "admin",
        password: Application.fetch_env!(:kiqside_host, :admin_password)
      )

  def allowed?(_, action, nil),
    do:
      action in ~w(pause resume retry cancel scale move workflow rate cron_on cron_off drain restart outbox outbox_retry)

  def allowed?(_, _, _), do: false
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
        <title>Kiqside</title>
        <script defer src="/assets/phoenix.min.js"></script>
        <script defer src="/assets/phoenix_live_view.min.js"></script>
        <script defer src="/assets/connect.js"></script>
      </head>
      <body>{@inner_content}</body>
    </html>
    """
  end
end

defmodule KiqsideHost.Controller do
  use Phoenix.Controller, formats: [:json]
  alias KiqsideHost.{Probe, Repo}

  def health(conn, _) do
    with {:ok, _} <- Repo.query("SELECT 1", [], timeout: 2000),
         {:ok, _} <- Kiqside.health() do
      json(conn, %{status: "ok"})
    else
      _ -> send_resp(conn, 503, "unavailable")
    end
  rescue
    _ -> send_resp(conn, 503, "unavailable")
  end

  def metrics(conn, _) do
    case Kiqside.Metrics.prometheus() do
      {:ok, text} -> conn |> put_resp_content_type("text/plain") |> send_resp(200, text)
      _ -> send_resp(conn, 503, "unavailable")
    end
  end

  def create(conn, _) do
    id = Base.url_encode64(:crypto.strong_rand_bytes(12))

    case Ecto.Multi.new() |> Kiqside.Outbox.add(:probe, Probe, [id]) |> Repo.transaction() do
      {:ok, %{probe: job}} -> conn |> put_status(202) |> json(%{id: job.id, probe: id})
      _ -> send_resp(conn, 503, "unavailable")
    end
  end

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
    plug(KiqsideHost.Access)
    plug(:fetch_session)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:put_root_layout, html: {KiqsideHost.Layout, :root})
  end

  pipeline :api do
    plug(KiqsideHost.Access)
    plug(:require_api_client)
  end

  defp require_api_client(conn, _) do
    if get_req_header(conn, "x-kiqside-client") == ["api"],
      do: conn,
      else: conn |> send_resp(403, "Missing X-Kiqside-Client") |> halt()
  end

  get("/health", KiqsideHost.Controller, :health)
  get("/metrics", KiqsideHost.Controller, :metrics)

  scope "/" do
    pipe_through(:api)
    post("/jobs", KiqsideHost.Controller, :create)
    get("/jobs/:id", KiqsideHost.Controller, :show)
  end

  scope "/" do
    pipe_through(:browser)
    live("/", Kiqside.Web)
  end
end

defmodule KiqsideHost.Endpoint do
  use Phoenix.Endpoint, otp_app: :kiqside_host
  @session [store: :cookie, key: "_kiqside", signing_salt: "kiqside-session", same_site: "Strict"]
  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]])
  plug(Plug.Static, at: "/assets", from: :phoenix, only: ~w(phoenix.min.js))
  plug(Plug.Static, at: "/assets", from: :phoenix_live_view, only: ~w(phoenix_live_view.min.js))
  plug(Plug.Static, at: "/assets", from: :kiqside_host, only: ~w(connect.js))
  plug(Plug.Session, @session)
  plug(KiqsideHost.Router)
end

defmodule KiqsideHost.Application do
  use Application
  alias KiqsideHost.{Repo, Endpoint}
  @impl true
  def start(_, _) do
    children = [
      Repo,
      %{id: :schema, start: {__MODULE__, :bootstrap, []}},
      {Kiqside.Outbox.Publisher, repo: Repo},
      {Phoenix.PubSub, name: KiqsideHost.PubSub},
      Endpoint
    ]

    Supervisor.start_link(children, strategy: :rest_for_one)
  end

  def bootstrap do
    :ok = Kiqside.Storage.Schema.migrate(Repo)
    :ok = Kiqside.Outbox.upgrade(Repo)
    :ignore
  end
end
