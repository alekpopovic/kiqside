defmodule ConfigTest do
  use ExUnit.Case

  test "reject invalid settings before starting workers" do
    assert :ok = Kiqside.Config.validate!()

    for {key, value} <- [
          timeout: -1,
          priority_queues: %{10 => "default"},
          priority_queues: [],
          shared_breakers: %{String => :bad},
          tenant_limits: [],
          storage: MissingBackend,
          keyring: [],
          worker_rates: %{String => :bad},
          alert_endpoints: [email: "https://localhost"],
          adapter: Kiqside.Storage.Cluster,
          batch_size: 101,
          tenant_limits: %{"east" => -1},
          worker_breakers: %{String => {0, 1}},
          adaptive: %{"missing" => {1, 5}},
          adaptive: %{"default" => {4, 3}},
          active_key: "missing",
          keyring: %{"invalid" => "bad"},
          rate_limits: [emails: {0, :minute}],
          storage_only: 1,
          queues: [emails: 0],
          require_workers: true,
          dead_limit: 0,
          workers: [String],
          result_ttl: "10",
          redis_url: "bad",
          max_retries: -1
        ] do
      previous = Application.fetch_env(:kiqside, key)

      try do
        Application.put_env(:kiqside, key, value)
        assert_raise ArgumentError, fn -> Kiqside.Config.validate!() end
      after
        case previous do
          :error -> Application.delete_env(:kiqside, key)
          {:ok, v} -> Application.put_env(:kiqside, key, v)
        end
      end
    end
  end
end
