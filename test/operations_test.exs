defmodule OperationsTest do
  use ExUnit.Case
  alias Kiqside.{Config, Cron, Flow, Policy, Runtime, Schema}
  alias Kiqside.Storage.{Cluster, Redis}

  defmodule Work do
    def perform(_), do: :ok

    def __kiqside_options__,
      do: [args_schema: [flag: :boolean, attrs: :map, values: :list, value: :number]]
  end

  defp setting(k, v) do
    old = Application.fetch_env(:kiqside, k)
    Application.put_env(:kiqside, k, v)

    on_exit(fn ->
      case old do
        :error -> Application.delete_env(:kiqside, k)
        {:ok, previous} -> Application.put_env(:kiqside, k, previous)
      end
    end)
  end

  test "validate typed maps and malformed workflow input" do
    assert :ok = Schema.validate(Work, [%{flag: true, attrs: %{}, values: [], value: 1.2}])
    assert {:error, :invalid_args} = Schema.validate(Work, [])
    assert {:error, :invalid_workflow} = Flow.start([])
    assert {:error, :invalid_step} = Flow.start([:invalid])
    assert {:error, :invalid_step} = Flow.start([{"step", Work, [], [:bad]}])
    assert {:error, :invalid_datetime} = Kiqside.enqueue_at(Work, [], :never)
    assert {:error, :invalid_batch} = Kiqside.enqueue_bulk(Work, [])
  end

  test "runtime cron changes take effect before matching a slot" do
    Kiqside.Tenant.bind("cron-test")
    entry = {"* * * * *", Work, [], []}
    setting(:cron, [entry])
    [{id, _, _, true}] = Runtime.entries()
    assert {:error, :unknown_cron} = Runtime.set_cron("absent", true)
    assert {:ok, 1} = Runtime.set_cron(id, false)
    assert [{_, _, _, false}] = Runtime.entries()
    parsed = Cron.parse(entry)
    assert is_nil(Cron.tick(parsed, DateTime.utc_now()))
    assert {:noreply, [^parsed], 5000} = Cron.handle_info(:timeout, [parsed])
    assert {:ok, 1} = Runtime.set_cron(id, true)
    assert {:error, :invalid_limit} = Runtime.set_rate("default", -1)
  end

  test "adaptive scaling respects limits and pauses" do
    setting(:adaptive, %{"emails" => {1, 2}})
    setting(:alert_depth, 2)
    setting(:balance_nodes, true)
    setting(:scale_wait_seconds, 1)
    assert :ok = Config.validate!()
    start_supervised!({Policy, nil})
    q = %{name: "emails", size: 5, paused: false}

    try do
      assert MapSet.new() == Policy.tick([%{q | size: 1}], MapSet.new())
      assert MapSet.new() == Policy.tick([Map.put(%{q | size: 1}, :head_age, 2)], MapSet.new())
      assert MapSet.new(["emails"]) == Policy.tick([q], MapSet.new())
      assert MapSet.new(["emails"]) == Policy.tick([%{q | paused: true}], MapSet.new(["emails"]))
      assert MapSet.new() == Policy.tick([%{q | size: 0}], MapSet.new())
      assert {:noreply, _, 5000} = Policy.handle_info(:timeout, MapSet.new())
    after
      Kiqside.scale("emails", 1)
    end
  end

  test "transport options validate sentinel and cluster settings" do
    setting(:sentinel, group: "test", sentinels: ["redis://localhost:26379"])
    assert :ok = Config.validate!()
    assert Redis.options(1)[:sentinel][:group] == "test"
    setting(:cluster_urls, [])
    assert_raise ArgumentError, fn -> Cluster.children() end
    assert {:error, _} = Redis.command(["PING"], 999)
  end
end

defmodule DistributionTest do
  use ExUnit.Case
  alias Kiqside.Distributions

  test "histograms are cumulative and isolated" do
    Kiqside.Tenant.bind("distribution")
    j = Kiqside.Job.new(__MODULE__, [])
    Distributions.observe(:start, j, %{})

    Distributions.observe(:stop, j, %{
      duration: System.convert_time_unit(20, :millisecond, :native)
    })

    Distributions.increment("retries", "Example", 1)
    {:ok, body} = Kiqside.Metrics.prometheus()
    assert body =~ ~s(kiqside_execution_seconds_bucket{queue="default",le="0.01"} 0)
    assert body =~ ~s(kiqside_execution_seconds_bucket{queue="default",le="0.05"} 1)
    assert body =~ ~s(kiqside_retries_total{worker="Example"} 1)
    assert body =~ "kiqside_wait_seconds_count"
    Kiqside.Tenant.bind("unused")
    assert [] = Distributions.render()
  end
end

defmodule AlertsTest do
  use ExUnit.Case
  alias Kiqside.Alerts

  test "send only queue information and suppress mentions" do
    assert %{queue: "q", depth: 5, tenant: nil} = Alerts.payload(:webhook, "q", 5, nil)
    assert %{text: text, mrkdwn: false} = Alerts.payload(:slack, "q", 5, nil)
    assert text =~ "5 pending"
    assert %{allowed_mentions: %{parse: []}} = Alerts.payload(:discord, "q", 5, nil)
    assert is_list(:httpc.ssl_verify_host_options(true))
  end
end
