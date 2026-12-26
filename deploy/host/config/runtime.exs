import Config
secret = System.get_env("SECRET_KEY_BASE") || Base.encode64(:crypto.strong_rand_bytes(64))
role = System.get_env("KIQSIDE_ROLE", "both")
true = role in ~w(worker web both)
seconds = String.to_integer(System.get_env("KIQSIDE_SESSION_SECONDS", "28800"))
true = seconds in 300..86400

ips =
  for ip <- String.split(System.get_env("KIQSIDE_ALLOWED_IPS", ""), ",", trim: true) do
    KiqsideHost.Access.network!(ip)
  end

attempts = String.to_integer(System.get_env("KIQSIDE_LOGIN_ATTEMPTS", "10"))
true = attempts in 1..1000

config :kiqside_host,
  passkey_origin:
    (case System.get_env("KIQSIDE_PASSKEY_ORIGIN") do
       value when value in [nil, ""] ->
         nil

       value ->
         uri = URI.parse(value)

         true =
           is_binary(uri.host) and is_nil(uri.path) and is_nil(uri.userinfo) and is_nil(uri.query) and
             is_nil(uri.fragment) and
             (uri.scheme == "https" or (uri.scheme == "http" and uri.host == "localhost"))

         value
     end),
  login_attempts: attempts,
  role: role,
  session_seconds: seconds,
  allowed_ips: ips

tenants = String.split(System.get_env("KIQSIDE_TENANTS", ""), ",", trim: true)

quotas =
  Jason.decode!(
    case System.get_env("KIQSIDE_TENANT_QUOTAS") do
      v when v in [nil, ""] -> "{}"
      value -> value
    end
  )

true =
  is_map(quotas) and
    Enum.all?(quotas, fn {tenant, limits} ->
      tenant in tenants and is_map(limits) and
        Enum.all?(limits, fn {k, n} ->
          k in ~w(outstanding concurrency) and is_integer(n) and n > 0
        end)
    end)

quota = fn key -> for {tenant, limits} <- quotas, n = limits[key], into: %{}, do: {tenant, n} end

config :kiqside,
  tenants: tenants,
  tenant_limits: quota.("outstanding"),
  tenant_concurrency: quota.("concurrency")

scopes =
  Jason.decode!(
    System.get_env("KIQSIDE_SCOPES")
    |> then(&if(&1 in [nil, ""], do: "{}", else: &1))
  )

true =
  is_map(scopes) and
    Enum.all?(scopes, fn {_, scope} ->
      is_map(scope) and
        Enum.all?(scope, fn {key, values} ->
          key in ~w(tenants queues actions) and is_list(values) and
            Enum.all?(values, &is_binary/1)
        end)
    end)

config :kiqside_host, scopes: scopes
config :kiqside, storage_only: role == "web"

password =
  if role == "worker",
    do: Base.encode64(:crypto.strong_rand_bytes(40)),
    else: System.fetch_env!("ADMIN_PASSWORD")

if byte_size(password) < 12, do: raise("Use an ADMIN_PASSWORD of at least 12 bytes")

users =
  Jason.decode!(
    case System.get_env("KIQSIDE_USERS") do
      v when v in [nil, ""] -> "{}"
      v -> v
    end
  )

admin = %{
  "role" => "admin",
  "password" => password,
  "totp" => System.get_env("ADMIN_TOTP") |> then(&if(&1 == "", do: nil, else: &1))
}

config :kiqside_host, users: KiqsideHost.Access.configure(Map.put(users, "admin", admin))
config :phoenix, :filter_parameters, ["password", "code", "token", "secret"]

config :kiqside_host, KiqsideHost.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: 4000],
  server: true,
  secret_key_base: secret,
  check_origin:
    String.split(
      System.get_env("ALLOWED_ORIGINS", "http://localhost:4000,http://127.0.0.1:4000"),
      ","
    ),
  live_view: [signing_salt: "kiqsidehost"]

config :kiqside_host, KiqsideHost.Repo,
  url: System.fetch_env!("DATABASE_URL"),
  pool_size: 5,
  log: false

storage =
  case System.get_env("KIQSIDE_STORAGE", "redis") do
    "redis" -> Kiqside.Storage.RedisBackend
    "postgres" -> Kiqside.Storage.Postgres
  end

config :kiqside,
  namespace: "host",
  storage: storage,
  repo: KiqsideHost.Repo,
  outbox_repo: KiqsideHost.Repo,
  redis_url: System.fetch_env!("REDIS_URL"),
  queues: [default: String.to_integer(System.get_env("KIQSIDE_CONCURRENCY", "8"))],
  batch_size: String.to_integer(System.get_env("KIQSIDE_BATCH_SIZE", "1")),
  adaptive_batch: true,
  alert_depth: 1000,
  dead_limit: String.to_integer(System.get_env("KIQSIDE_DEAD_LIMIT", "10000")),
  workers: [KiqsideHost.Probe],
  cron_workers: [KiqsideHost.Probe],
  require_workers: true

config :kiqside_web, pubsub: KiqsideHost.PubSub, authorize: {KiqsideHost.Access, :allowed?}

config :kiqside_web,
  drafts: KiqsideHost.Drafts,
  accounts: KiqsideHost.Accounts,
  activity: KiqsideHost.Activity,
  editor_workers: [KiqsideHost.Probe]

keys =
  case System.get_env("KIQSIDE_API_KEYS") do
    v when v in [nil, ""] -> %{}
    json -> Jason.decode!(json)
  end

config :kiqside_host, api_keys: KiqsideHost.Access.keys(keys)

if System.get_env("KIQSIDE_OBSERVABILITY") == "true" do
  config :opentelemetry, resource: [service: [name: "kiqside-" <> role]], traces_exporter: :otlp

  config :opentelemetry_exporter,
    otlp_protocol: :http_protobuf,
    otlp_endpoint: System.get_env("KIQSIDE_OTLP", "http://tempo:4318")

  config :kiqside, middleware: [Kiqside.Tracing]
  config :kiqside_host, logs: true
else
  config :opentelemetry, traces_exporter: :none
end

if maximum = System.get_env("KIQSIDE_MAX_PROCESSORS") |> then(&if(&1 == "", do: nil, else: &1)) do
  low = String.to_integer(System.get_env("KIQSIDE_CONCURRENCY", "8"))
  high = String.to_integer(maximum)
  true = low <= high and high <= 100

  config :kiqside,
    adaptive: %{"default" => {low, high}},
    balance_nodes: true,
    scale_wait_seconds: 5
end

if role != "worker" and System.get_env("OIDC_ISSUER") not in [nil, ""] do
  issuer = System.fetch_env!("OIDC_ISSUER")
  callback = System.fetch_env!("OIDC_REDIRECT_URI")

  for url <- [issuer, callback] do
    %URI{scheme: "https", host: h} = URI.parse(url)
    true = is_binary(h) and h != ""
  end

  subjects = Jason.decode!(System.fetch_env!("OIDC_SUBJECTS"))

  true =
    is_map(subjects) and
      Enum.all?(subjects, fn {s, r} -> s != "" and r in ~w(viewer operator admin) end)

  config :kiqside_host, :oidc,
    base_url: issuer,
    redirect_uri: callback,
    client_id: System.fetch_env!("OIDC_CLIENT_ID"),
    client_secret: System.fetch_env!("OIDC_CLIENT_SECRET"),
    nonce: true,
    code_verifier: true,
    subjects: subjects,
    revision: Base.url_encode64(:crypto.strong_rand_bytes(24))
end

sentinels = String.split(System.get_env("KIQSIDE_SENTINELS", ""), ",", trim: true)

if storage == Kiqside.Storage.RedisBackend and sentinels != [] do
  config :kiqside,
    sentinel: [group: System.get_env("KIQSIDE_SENTINEL_GROUP", "jobs"), sentinels: sentinels]
end
