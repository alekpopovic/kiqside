defmodule PreflightTest do
  use ExUnit.Case
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "second invalid item never leaves the first in Redis" do
    Kiqside.pause(:emails)
    on_exit(fn -> Kiqside.resume(:emails) end)
    nested = Enum.reduce(1..1100, 1, fn _, x -> [x] end)
    assert {:error, _} = Work.enqueue_bulk([[1], [nested]], queue: :emails)
    assert {:ok, 0} = Adapter.command(["LLEN", Config.key("queue:emails")])
  end

  test "validate all destination types before writing" do
    key = Config.key("queue:wrong")
    Adapter.command(["SET", key, "bad"])
    on_exit(fn -> Adapter.command(["DEL", key]) end)
    raw = Jason.encode!(%{id: "preflight"})

    assert {:error, _} =
             Adapter.eval(
               File.read!("priv/lua/bulk.lua"),
               ~w(queue:probe unused queue:wrong unused),
               [0, raw, 0, raw]
             )

    assert {:ok, 0} = Adapter.command(["LLEN", Config.key("queue:probe")])
  end

  test "size and depth limits reject before submission" do
    assert {:error, :payload_too_large} = Work.enqueue([String.duplicate("x", 1_048_576)])

    assert {:error, :payload_too_deep} =
             Work.enqueue([Enum.reduce(1..80, nil, fn _, x -> [x] end)])
  end
end
