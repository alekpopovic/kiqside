import Config

if config_env() == :test do
  config :kiqside,
    namespace: "kiqside-test-#{System.pid()}-#{System.system_time()}",
    queues: [default: 2, emails: 1]
end
