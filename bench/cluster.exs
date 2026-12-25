# MIX_ENV=test KIQ_CLUSTER_URLS=redis://127.0.0.1:17400,... mix run --no-start bench/cluster.exs
defmodule ClusterProbe do
  use Kiqside.Worker

  def perform([x]) do
    send(ClusterProbe, x)
    :ok
  end
end

Process.register(self(), ClusterProbe)
urls = String.split(System.fetch_env!("KIQ_CLUSTER_URLS"), ",")
Application.put_env(:kiqside, :cluster_urls, urls)
Application.put_env(:kiqside, :adapter, Kiqside.Storage.Cluster)
Application.put_env(:kiqside, :namespace, "smoke-#{System.system_time()}")
{:ok, _} = Application.ensure_all_started(:kiqside)

for id <- 1..20 do
  {:ok, _} = ClusterProbe.enqueue_in([id], 0)
end

seen =
  for _ <- 1..20, into: MapSet.new() do
    receive do
      i when is_integer(i) -> i
    after
      5000 -> raise "cluster did not drain"
    end
  end

true = seen == MapSet.new(1..20)
IO.puts("Cluster delivered all 20 jobs")

if System.get_env("KIQ_SWITCH") == "1" do
  {:ok, 1} = Kiqside.pause(:default)
  {:ok, job} = ClusterProbe.enqueue([99])
  key = Kiqside.Config.key("jobs")

  cli = fn p, args ->
    {output, 0} = System.cmd("redis-cli", ["-p", to_string(p), "--raw" | args])
    String.trim(output)
  end

  owner = Enum.find(17400..17402, fn p -> cli.(p, ["HEXISTS", key, "@" <> job.id]) == "1" end)

  replica =
    Enum.find(17403..17405, fn p ->
      cli.(p, ["INFO", "replication"]) =~ "master_port:#{owner}\r"
    end)

  "OK" = cli.(replica, ["CLUSTER", "FAILOVER"])

  true =
    Enum.any?(1..100, fn _ ->
      Process.sleep(100)
      String.starts_with?(cli.(owner, ["HEXISTS", key, "@" <> job.id]), "MOVED")
    end)

  {:ok, _} = Kiqside.pending(job.id)
  {:ok, 1} = Kiqside.resume(:default)

  receive do
    99 -> IO.puts("Cluster failover delivered pending work")
  after
    5000 -> raise "Missing work after primary transition"
  end
end
