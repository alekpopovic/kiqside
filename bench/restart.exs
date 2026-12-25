# MIX_ENV=test mix run --no-start bench/restart.exs
# Uses a private Unix socket so the test cannot stop any existing Redis service.
alias Kiqside.Storage.{Adapter, Reservations}
dir = Path.join(System.tmp_dir!(), "kiqside-restart-#{System.pid()}-#{System.system_time()}")
File.mkdir!(dir)
socket = Path.join(dir, "redis.sock")

start = fn ->
  {_, 0} =
    System.cmd("redis-server", [
      "--port",
      "0",
      "--unixsocket",
      socket,
      "--dir",
      dir,
      "--daemonize",
      "yes",
      "--pidfile",
      Path.join(dir, "pid"),
      "--logfile",
      Path.join(dir, "log"),
      "--appendonly",
      "yes",
      "--appendfsync",
      "always"
    ])

  true =
    Enum.any?(1..100, fn _ ->
      Process.sleep(25)
      File.exists?(socket)
    end)
end

stop = fn ->
  System.cmd("redis-cli", ["-s", socket, "shutdown", "nosave"], stderr_to_stdout: true)
end

try do
  start.()
  Application.put_env(:kiqside, :adapter, Kiqside.Storage.External)
  Application.put_env(:kiqside, :connection, :restart_redis)
  Application.put_env(:kiqside, :tenants, [])
  {:ok, _} = Application.ensure_all_started(:redix)

  {:ok, _} =
    Redix.start_link(host: {:local, socket}, port: 0, name: :restart_redis, sync_connect: true)

  {:ok, _} = Application.ensure_all_started(:kiqside)
  raw = Jason.encode!(%{queue: "stalled", id: "restart"})
  Adapter.command(["LPUSH", Kiqside.Config.key("queue:stalled"), raw])
  {:ok, old, ^raw} = Reservations.reserve(["stalled"])
  {_, 0} = stop.()
  {:error, _} = Kiqside.health()
  start.()

  true =
    Enum.any?(1..50, fn _ ->
      Process.sleep(250)
      match?({:ok, _}, Kiqside.health())
    end)

  {:ok, 1} = Adapter.command(["HEXISTS", Kiqside.Config.key("active"), old])
  Adapter.command(["ZADD", Kiqside.Config.key("expires"), 0, old])
  Kiqside.Recovery.recover()
  {:ok, new, ^raw} = Reservations.reserve(["stalled"])
  {:ok, 0} = Reservations.finish(old, :ok)
  {:ok, 1} = Reservations.finish(new, :ok)
  IO.puts("AOF restart and stale acknowledgement checks passed")
after
  Application.stop(:kiqside)
  stop.()
  File.rm_rf!(dir)
end
