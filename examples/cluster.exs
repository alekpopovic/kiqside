# MIX_ENV=test KIQ_CLUSTER_URLS=redis://...,redis://... mix run --no-start examples/cluster.exs
urls = String.split(System.fetch_env!("KIQ_CLUSTER_URLS"), ",", trim: true)
Application.put_env(:kiqside, :cluster_urls, urls)
Application.put_env(:kiqside, :adapter, Kiqside.Storage.Cluster)
Application.put_env(:kiqside, :namespace, "cluster-demo-#{System.system_time()}")
Application.put_env(:kiqside, :tenants, ["demo"])
{:ok, _} = Application.ensure_all_started(:kiqside)

defmodule Demo.Invoice do
  use Kiqside.Worker
  def perform([amount]), do: {:ok, amount * 2}
end

Kiqside.Tenant.run("demo", fn ->
  {:ok, j} = Demo.Invoice.enqueue([21])

  true =
    Enum.any?(1..100, fn _ ->
      Process.sleep(50)
      Kiqside.result(j.id) == {:ok, 42}
    end)

  IO.puts("Cluster delivered a tenant-scoped result")
end)
