ExUnit.start()
defmodule DraftsTest do
  use ExUnit.Case
  alias KiqsideHost.{Drafts, Repo}
  test "drafts survive a new client and remain scoped to the actor and tenant" do
    start_supervised!(Repo)
    Drafts.migrate()
    draft = {"key", [{"demo", KiqsideHost.Probe, [1], [after: []]}]}
    :ok = Drafts.draft("alice", draft)
    assert ^draft = Task.async(fn -> Drafts.draft("alice", :read) end) |> Task.await()
    assert nil == Drafts.draft("bob", :read)
    Kiqside.Tenant.bind("other")
    assert nil == Drafts.draft("alice", :read)
    Kiqside.Tenant.bind(nil)
    Drafts.draft("alice", nil)
    assert nil == Drafts.draft("alice", :read)
  end
end
