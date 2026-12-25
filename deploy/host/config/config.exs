import Config

config :kiqside_host, KiqsideHost.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  pubsub_server: KiqsideHost.PubSub

config :phoenix, :json_library, Jason
