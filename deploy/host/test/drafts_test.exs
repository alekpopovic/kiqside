for app <- [:ecto_sql, :postgrex, :plug_crypto], do: Application.ensure_all_started(app)
ExUnit.start()

defmodule DraftsTest do
  use ExUnit.Case
  alias KiqsideHost.{Drafts, Repo}

  test "rotation keeps the role and rejects the old key" do
    start_supervised!(Repo)
    alias KiqsideHost.Accounts
    Accounts.migrate()
    name="rot#{System.unique_integer([:positive])}"
    old=Base.encode16(:crypto.strong_rand_bytes(32))
    new=Base.encode16(:crypto.strong_rand_bytes(32))
    assert :inactive=Accounts.rotate(name,new)
    assert "API key saved"=Accounts.change(%{"action"=>"key","name"=>name,"token"=>old,"role"=>"viewer"})
    assert :ok=Accounts.rotate(name,new)
    assert nil==Accounts.key(old)
    assert {^name,^new,"viewer"}=Accounts.key(new)
    Accounts.change(%{"action"=>"drop","name"=>name})
  end

  test "drafts survive a new client and remain scoped to the actor and tenant" do
    start_supervised!(Repo)
    Drafts.migrate()
    draft = {"key", [{"demo", KiqsideHost.Probe, [1], [after: []]}]}
    :ok = Drafts.draft("alice", draft)
    [[stored]] = Repo.query!("SELECT draft FROM kiqside_drafts WHERE owner=$1", [Jason.encode!([nil, "alice"])]).rows
    assert String.starts_with?(stored, "v1:")
    refute String.contains?(stored, "demo")
    assert ^draft = Task.async(fn -> Drafts.draft("alice", :read) end) |> Task.await()
    assert nil == Drafts.draft("bob", :read)
    Kiqside.Tenant.bind("other")
    assert nil == Drafts.draft("alice", :read)
    :ok = Drafts.draft("alice", draft)
    KiqsideHost.Accounts.migrate()
    assert "User removed" = KiqsideHost.Accounts.change(%{"action"=>"delete","name"=>"alice"})
    assert nil == Drafts.draft("alice", :read)
    Kiqside.Tenant.bind(nil)
    assert nil == Drafts.draft("alice", :read)
    Drafts.draft("alice", nil)
    assert nil == Drafts.draft("alice", :read)
  end

  test "managed factors require verification and expired keys are refused" do
    alias KiqsideHost.Accounts
    start_supervised!(Repo)
    Accounts.migrate()
    name = "fixture" <> Integer.to_string(System.system_time())
    token = Base.encode16(:crypto.strong_rand_bytes(32))
    secret = :crypto.strong_rand_bytes(20)

    assert "User saved" =
             Accounts.change(%{
               "action" => "user",
               "name" => name,
               "password" => token,
               "role" => "viewer"
             })

    params = %{
      "action" => "factor",
      "name" => name,
      "secret" => Base.encode32(secret),
      "code" => NimbleTOTP.verification_code(secret)
    }

    assert "MFA enabled" = Accounts.change(params)
    assert Accounts.user(name).totp == secret
    recovery = Base.encode16(:crypto.strong_rand_bytes(16))
    params = Map.put(params, "code", NimbleTOTP.verification_code(secret))
    other=Base.encode16(:crypto.strong_rand_bytes(16))
    assert "MFA enabled" = Accounts.change(Map.put(params, "recovery_code", recovery<>","<>other))
    refute KiqsideHost.Access.authenticate(name, "wrong", recovery)
    assert [^name, _, _] = KiqsideHost.Access.authenticate(name, token, recovery)
    refute KiqsideHost.Access.authenticate(name, token, recovery)
    assert [^name, _, _] = KiqsideHost.Access.authenticate(name,token,other)
    for _ <- 1..10, do: Accounts.login_result(name,false)
    refute Accounts.unlocked?(name)
    Repo.query!("UPDATE kiqside_login_failures SET expires=now() WHERE name=$1",[name])
    assert Accounts.unlocked?(name)

    assert "API key saved" =
             Accounts.change(%{
               "action" => "key",
               "name" => name,
               "token" => token,
               "role" => "viewer",
               "days" => "1"
             })

    assert {^name, _, _} = Accounts.key(token)
    Repo.query!("UPDATE kiqside_keys SET expires=now() WHERE name=$1", [name])
    refute Accounts.key(token)
  end
end

defmodule ActivityTest do
  use ExUnit.Case
  alias KiqsideHost.{Activity,Repo}

  test "hourly aggregates survive flush retries and stay scoped to queue and tenant" do
    start_supervised!(Repo)
    Activity.migrate()
    pid=start_supervised!(Activity)
    q="probe-#{System.system_time()}"
    Kiqside.Tenant.bind("east")
    for _ <- 1..1200, do: Activity.observe([:kiqside,:job,:stop],%{},%{queue: q},nil)
    Activity.observe([:kiqside,:job,:dead],%{},%{queue: q},nil)
    for _ <- 1..2 do
      send(pid,:flush)
      :sys.get_state(pid)
    end
    assert Enum.any?(Activity.read(90,q), &(&1.attempts == 1201 and &1.dead == 1 and &1.minutes > 0))
    assert %{attempts: 0,minutes: m} = List.last(Activity.read(1,q<>"other"))
    assert m > 0
    Kiqside.Tenant.bind(nil)
    assert Enum.all?(Activity.read(7,q), &(&1.attempts == 0))
  end
end
