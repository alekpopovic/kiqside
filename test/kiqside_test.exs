defmodule KiqsideTest do
  use ExUnit.Case

  defmodule Probe do
    use Kiqside.Worker

    def perform([name]) do
      send(KiqsideTest, {:performed, name})
      :ok
    end
  end

  test "a module survives the Redis round trip" do
    Process.register(self(), __MODULE__)
    assert {:ok, _} = Probe.enqueue(["hello"])
    assert_receive {:performed, "hello"}, 7000
  end

  test "nested arguments keep string keys" do
    job = Kiqside.Job.new(Probe, [%{"external" => 1}])
    assert {:ok, %{args: [%{"external" => 1}]}} = Kiqside.Job.decode(Jason.encode!(job))
    assert {:error, _} = Kiqside.Job.decode("[]")
  end
end
