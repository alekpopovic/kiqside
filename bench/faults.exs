# MIX_ENV=test mix run --no-start bench/faults.exs
# Requires Docker with host networking, curl and an isolated Redis on loopback.
port = URI.parse(System.fetch_env!("REDIS_URL")).port
api = "http://127.0.0.1:18474/proxies"

{id, 0} =
  System.cmd(
    "docker",
    ~w(run -d --rm --network host ghcr.io/shopify/toxiproxy:2.12.0 -host 127.0.0.1 -port 18474)
  )

post = fn path, body ->
  {_, 0} =
    System.cmd("curl", [
      "-fsS",
      "--retry",
      "5",
      "--retry-connrefused",
      "-H",
      "Content-Type: application/json",
      "-d",
      Jason.encode!(body),
      api <> path
    ])
end

try do
  post.("", %{name: "jobs", listen: "127.0.0.1:16482", upstream: "127.0.0.1:#{port}"})
  Application.put_env(:kiqside, :redis_url, "redis://127.0.0.1:16482")
  {:ok, _} = Application.ensure_all_started(:kiqside)
  {:ok, _} = Kiqside.health()
  {:ok, 1} = Kiqside.pause(:default)

  {:ok, 1} =
    Kiqside.Storage.Adapter.command(["LPUSH", Kiqside.Config.key("queue:probe"), "sample"])

  {:ok, token, "sample"} = Kiqside.Storage.Reservations.reserve(["probe"])
  post.("/jobs", %{enabled: false})
  Process.sleep(String.to_integer(System.get_env("PARTITION_MS", "250")))
  {:error, _} = Kiqside.health()
  {:error, _} = Kiqside.Storage.Reservations.finish(token, :ok)
  started = System.monotonic_time(:millisecond)
  post.("/jobs", %{enabled: true})

  true =
    Enum.any?(1..60, fn _ ->
      Process.sleep(250)
      match?({:ok, _}, Kiqside.health())
    end)

  {:ok, _} = Kiqside.Storage.Adapter.command(["ZADD", Kiqside.Config.key("expires"), 0, token])
  Kiqside.Recovery.recover()
  {:ok, 0} = Kiqside.Storage.Reservations.finish(token, :ok)
  {:ok, 1} = Kiqside.resume(:default)
  IO.puts("Redis connectivity restored in #{System.monotonic_time(:millisecond) - started} ms")
after
  Application.stop(:kiqside)
  System.cmd("docker", ["stop", String.trim(id)])
end
