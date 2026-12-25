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
