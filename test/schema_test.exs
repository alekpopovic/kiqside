defmodule SchemaTest do
  use ExUnit.Case
  use Kiqside.Testing

  defmodule Mail do
    use Kiqside.Worker, args_schema: [user_id: :integer, email: :string]
    def perform(_), do: :ok
  end

  test "required typed fields survive JSON decoding" do
    assert {:error, :invalid_args} = Mail.enqueue([%{email: "x"}])
    assert {:error, :invalid_args} = Mail.enqueue([%{email: "x", user_id: "7"}])
    assert {:ok, _} = Mail.enqueue([%{email: "x", user_id: 7}])
    assert :ok = perform_job(Mail)
  end
end
