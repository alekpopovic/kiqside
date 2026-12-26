import Config
secret = System.get_env("SECRET_KEY_BASE") || Base.encode64(:crypto.strong_rand_bytes(64))
password = System.fetch_env!("ADMIN_PASSWORD")
if byte_size(password) < 12, do: raise("Use an ADMIN_PASSWORD of at least 12 bytes")
config :kiqside_host, admin_password: password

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
  workers: [KiqsideHost.Probe],
  require_workers: true

config :kiqside_web, authorize: {KiqsideHost.Access, :allowed?}
config :kiqside_web, editor_workers: [KiqsideHost.Probe]
