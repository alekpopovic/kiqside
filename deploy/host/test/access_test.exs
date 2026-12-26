ExUnit.start()

defmodule AccessTest do
  use ExUnit.Case
  alias KiqsideHost.Access

  test "roles, password and second factor are checked separately" do
    pass = "fixture-only-password"

    users =
      Access.configure(%{
        "a" => %{"role" => "viewer", "password" => pass},
        "b" => %{
          "role" => "operator",
          "password" => pass,
          "totp" => Base.encode32(:crypto.strong_rand_bytes(20))
        }
      })

    Application.put_env(:kiqside_host, :users, users)
    assert ["a", _, _] = Access.authenticate("a", pass, nil)
    refute Access.authenticate("a", "missing", nil)
    refute Access.authenticate("b", pass, nil)
    refute Access.allowed?(%{assigns: %{role: "viewer"}}, "pause", nil)
    assert Access.allowed?(%{assigns: %{role: "operator"}}, "retry", nil)
    refute Access.allowed?(%{assigns: %{role: "operator"}}, "restart", nil)
  end

  test "rate limiter separates API traffic from sign-in attempts" do
    start_supervised!(KiqsideHost.Throttle)
    conn = Plug.Test.conn(:get, "/")
    for _ <- 1..20, do: refute(KiqsideHost.Throttle.call(conn, :login).halted)
    assert KiqsideHost.Throttle.call(conn, :login).status == 429
    refute KiqsideHost.Throttle.call(conn, :api).halted
    token = String.duplicate("t", 32)
    keys = Access.keys(%{"monitor" => %{"key" => token, "role" => "viewer"}})
    Application.put_env(:kiqside_host, :api_keys, keys)

    assert Access.call(Plug.Conn.put_req_header(conn, "authorization", "Bearer " <> token), :api).assigns.role ==
             "viewer"
  end

  test "CLI password digests are interoperable" do
    users =
      Access.configure(%{
        "reader" => %{
          "role" => "viewer",
          "pbkdf2" => [
            "00000000000000000000000000000000",
            "af7f25fae092c313b1b9337d74abb3c14b3a8683c9cf55afeab3056a10d30033"
          ]
        }
      })

    Application.put_env(:kiqside_host, :users, users)
    assert ["reader", _, _] = Access.authenticate("reader", "fixture-password", nil)
    refute Access.authenticate("reader", "other", nil)
  end
end

defmodule IdentityTest do
  use ExUnit.Case
  test "only named issuer subjects map to single sign-on roles" do
    Application.put_env(:kiqside_host,:oidc,subjects: %{"42"=>"viewer"},revision: "r")
    on_exit(fn -> Application.delete_env(:kiqside_host,:oidc) end)
    assert %{role: "viewer"}=KiqsideHost.OIDC.identity("oidc:42")
    refute KiqsideHost.OIDC.identity("42")
    refute KiqsideHost.OIDC.identity("oidc:43")
  end
end

defmodule OIDCRequestTest do
  use ExUnit.Case
  test "authorization redirects bind unique nonce, state and verifier to the browser" do
    Application.put_env(:kiqside_host,:oidc,client_id: "test",code_verifier: true,base_url: "https://id.example.org",redirect_uri: "https://app.example.org/auth/oidc/callback",openid_configuration: %{"authorization_endpoint"=>"https://id.example.org/auth"})
    on_exit(fn -> Application.delete_env(:kiqside_host,:oidc) end)
    values=for _ <- 1..2 do
      conn=Plug.Test.conn(:get,"/auth/oidc") |> Plug.Test.init_test_session(%{}) |> KiqsideHost.OIDC.request(%{})
      {params,_}=Plug.Conn.get_session(conn,:oidc)
      [url]=Plug.Conn.get_resp_header(conn,"location")
      query=URI.decode_query(URI.parse(url).query)
      assert query["nonce"]==params.nonce and is_binary(params.nonce)
      assert query["state"]==params.state
      assert query["code_challenge_method"]=="S256"
      params.nonce
    end
    assert length(Enum.uniq(values))==2
  end
  test "a queue scope narrows actions and cannot elevate the actor" do
    alias KiqsideHost.Access
    scoped = %{assigns: %{role: "operator",audit_actor: "ops"}}
    Application.put_env(:kiqside_host,:scopes,%{"ops"=>%{"queues"=>["default"],"tenants"=>["east"],"actions"=>["pause","scale"]}})
    on_exit(fn -> Application.delete_env(:kiqside_host,:scopes) end)
    assert Access.allowed_targets?(scoped,"pause","east",["default"])
    refute Access.allowed_targets?(scoped,"pause","east",["default","private"])
    refute Access.allowed?(scoped,"scale","east")
    refute Access.allowed?(scoped,"pause","west")
    refute Access.allowed?(scoped,"retry",nil)
  end
end

defmodule PeerTest do
  use ExUnit.Case
  alias KiqsideHost.Access
  test "only trusted direct peers can reach the login endpoint" do
    Application.put_env(:kiqside_host,:allowed_ips,[{10,0,0,1}])
    on_exit(fn -> Application.delete_env(:kiqside_host,:allowed_ips) end)
    conn = Plug.Test.conn(:get, "/login") |> Plug.Conn.put_req_header("x-forwarded-for","10.0.0.1")
    assert Access.restrict(conn, []).status == 403
    refute Access.restrict(%{conn | remote_ip: {10,0,0,1}}, []).halted
    refute Access.restrict(Plug.Test.conn(:get, "/health"), []).halted
  end
end

defmodule NetworkTest do
  use ExUnit.Case
  alias KiqsideHost.Access
  test "exact and non-byte aligned IPv4/IPv6 networks" do
    Application.put_env(:kiqside_host,:allowed_ips,Enum.map(["10.0.0.0/23","2001:db8::/33","127.0.0.1"], &Access.network!/1))
    on_exit(fn -> Application.delete_env(:kiqside_host,:allowed_ips) end)
    assert Access.allowed_ip?({10,0,1,255})
    assert Access.allowed_ip?({127,0,0,1})
    refute Access.allowed_ip?({10,0,2,0})
    assert Access.allowed_ip?({0x2001,0xdb8,1,0,0,0,0,0})
    refute Access.allowed_ip?({0x2001,0xdb8,0x8000,0,0,0,0,0})
    assert_raise MatchError,fn -> Access.network!("192.168.1.1/33") end
  end
end
