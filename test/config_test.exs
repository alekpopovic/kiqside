defmodule ConfigTest do
  use ExUnit.Case

  test "reject invalid settings before starting workers" do
    assert :ok = Kiqside.Config.validate!()

    for {key, value} <- [
          timeout: -1,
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
