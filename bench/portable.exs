defmodule PortableWorker do
  use Kiqside.Worker

  def perform([name]) do
    send(PortableWorker, name)
    :ok
  end
end

Process.register(self(), PortableWorker)
Application.put_env(:kiqside, :storage, Kiqside.Storage.ETS)
{:ok, _} = Application.ensure_all_started(:kiqside)

{:ok, _} =
  Kiqside.Workflow.enqueue([
    {:a, PortableWorker, ["a"], []},
    {:b, PortableWorker, ["b"], [after: [:a]]}
  ])

for expected <- ["a", "b"] do
  receive do
    ^expected -> :ok
  after
    4000 -> raise "Workflow stalled"
  end
end

{:ok, %{storage: :up}} = Kiqside.health()
IO.puts("ETS workflow complete without Redis")
{:ok, _} = Kiqside.Insights.audit("test", "job", "ok", "probe")
%{audit: [_]} = Kiqside.Insights.snapshot()
{:ok, []} = Kiqside.Nodes.list()
{:ok, _} = Kiqside.History.list()
{:ok, _} = Kiqside.Metrics.prometheus()
