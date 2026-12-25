defmodule SchemaTest do
  use ExUnit.Case
  use Kiqside.Testing

  defmodule Mail do
    use Kiqside.Worker, args_schema: [user_id: :integer, email: :string]
    def perform(_), do: :ok
  end

  test "temporary mode restores the caller and drains matching jobs" do
    with_mode(:disabled, fn -> Mail.enqueue([%{email: "a", user_id: 42}]) end)
    Mail.enqueue([%{email: "a", user_id: 42}])
    assert [_] = all_enqueued(worker: Mail)
    assert [:ok] = drain_all()
  end

  test "required typed fields survive JSON decoding" do
    assert {:error, :invalid_args} = Mail.enqueue([%{email: "x"}])
    assert {:error, :invalid_args} = Mail.enqueue([%{email: "x", user_id: "7"}])
    assert {:ok, _} = Mail.enqueue([%{email: "x", user_id: 7}])
    assert :ok = perform_job(Mail)
  end
end
