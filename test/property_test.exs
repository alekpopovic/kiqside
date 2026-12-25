defmodule PropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias Kiqside.Job

  defmodule Echo do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  property "valid jobs round-trip without atomizing user keys" do
    check all(
            args <-
              list_of(map_of(string(:alphanumeric), integer(), max_length: 5), max_length: 5),
            retries <- integer(0..50)
          ) do
      {:ok, j} = Job.build(Echo, args, max_retries: retries)
      assert {:ok, ^j} = Job.decode(Jason.encode!(j))
    end
  end
end
