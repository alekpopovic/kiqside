defmodule FeedTest do
  use ExUnit.Case
  alias Kiqside.Web.Feed

  test "concurrent readers share a sample until the next broadcast" do
    {:ok, _} = Application.ensure_all_started(:phoenix_pubsub)
    start_supervised!({Phoenix.PubSub, name: FeedTest.Bus})
    pid = start_supervised!({Feed, FeedTest.Bus})
    Phoenix.PubSub.subscribe(FeedTest.Bus, "kiqside:refresh")
    ids = 1..20 |> Task.async_stream(fn _ -> Feed.fetch(:test, &make_ref/0) end) |> Enum.uniq()
    assert [{:ok, ref}] = ids
    Feed.draft("alice", {ref, [:step]})
    assert Feed.draft("alice", :read) == {ref, [:step]}
    assert Feed.draft("bob", :read) == nil
    parent = self()

    slow =
      Task.async(fn ->
        Feed.fetch(:slow, fn ->
          send(parent, {:loading, self()})

          receive do
            :done -> :finished
          end
        end)
      end)

    assert_receive {:loading, loader}, 2000
    assert :ok = Feed.fetch(:other, fn -> :ok end)
    send(loader, :done)
    assert :finished = Task.await(slow)
    for _ <- 1..20, do: Feed.changed()
    assert_receive :refresh, 1000
    refute Feed.fetch(:test, &make_ref/0) == ref
    send(pid, :tick)
    assert_receive :refresh
    refute Feed.fetch(:test, &make_ref/0) == ref
  end
end
