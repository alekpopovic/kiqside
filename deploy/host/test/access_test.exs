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
end
