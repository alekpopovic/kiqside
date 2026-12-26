defmodule AdminTest do
  use ExUnit.Case

  test "bulk, scaling and tenant changes require authorization" do
    for {event, params} <- [
          {"bulk", %{"op" => "cancel", "ids" => "1 2"}},
          {"scale", %{"id" => "default", "target" => "1"}},
          {"tenant", %{"tenant" => "private"}}
        ] do
      assert {:noreply, s} =
               Kiqside.Web.handle_event(event, params, %Phoenix.LiveView.Socket{
                 assigns: %{__changed__: nil}
               })

      assert s.assigns.notice == "Access denied"
    end
  end

  test "CSV escapes formula prefixes and quotes" do
    assert Kiqside.Web.Panels.export([%{"id" => "=x\""}], :csv) =~ "'=x\"\""
  end
end

defmodule LegacyAccessTest do
  use ExUnit.Case
  def legacy(_socket), do: true

  test "existing admin callbacks do not opt in to new controls" do
    Application.put_env(:kiqside_web, :authorize, {__MODULE__, :legacy})
    on_exit(fn -> Application.delete_env(:kiqside_web, :authorize) end)

    for action <- ~w(move create_queue rate cron_on cron_off drain restart outbox_retry) do
      assert {:noreply, s} =
               Kiqside.Web.handle_event(
                 action,
                 %{"id" => "1", "queue" => "new", "target" => "1"},
                 %Phoenix.LiveView.Socket{
                   assigns: %{__changed__: nil}
                 }
               )

      assert s.assigns.notice == "Access denied"
    end
  end
end

defmodule EditorTest do
  use ExUnit.Case
  alias Kiqside.Web.Editor

  test "workers and earlier steps must be allowlisted" do
    Application.put_env(:kiqside_web, :editor_workers, [__MODULE__])
    on_exit(fn -> Application.delete_env(:kiqside_web, :editor_workers) end)
    params = %{"worker" => "EditorTest", "name" => "one", "args" => "[]"}
    assert :error = Editor.add([], Map.put(params, "parents", ["missing"]))
    assert :error = Editor.add([], %{params | "worker" => "String"})
    assert {:ok, steps} = Editor.add([], params)
    assert :error = Editor.add(steps, params)
    assert :error = Editor.add([], Map.put(params, "condition", "failure"))

    assert {:ok, branch} =
             Editor.add(
               steps,
               Map.merge(params, %{
                 "name" => "fail",
                 "parents" => ["one"],
                 "condition" => "failure"
               })
             )

    assert :error = Editor.unlink(branch, "one", "fail")
    assert [{"one", [], 0, "success"}, {"fail", ["one"], 1, "failure"}] = Editor.graph(branch)

    assert {:ok, [_, {"two", _, _, [after: ["one"]]}]} =
             Editor.add(steps, Map.merge(params, %{"name" => "two", "parents" => ["one"]}))
  end
end

defmodule PortableDraftTest do
  use ExUnit.Case
  alias Kiqside.Web.Editor

  test "definitions enforce versions, order, approvals, deadlines and the worker list" do
    saved = Application.get_env(:kiqside_web, :editor_workers, [])
    Application.put_env(:kiqside_web, :editor_workers, [__MODULE__])
    on_exit(fn -> Application.put_env(:kiqside_web, :editor_workers, saved) end)

    params = %{
      "name" => "a",
      "worker" => inspect(__MODULE__),
      "args" => "[]",
      "approval" => "on",
      "deadline" => "2030-01-01T00:00"
    }

    assert {:ok, steps} = Editor.add([], params)
    raw = Editor.definition(steps)
    assert {:ok, ^steps} = Editor.parse(raw)
    assert :error = Editor.parse(String.replace(raw, inspect(__MODULE__), "Unlisted"))
    assert :error = Editor.parse(String.replace(raw, "true", "1"))
    assert :error = Editor.parse("{}")
    assert :error = Editor.add([], Map.put(params, "deadline", "invalid"))
  end
end
