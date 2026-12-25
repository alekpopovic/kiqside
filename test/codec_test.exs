defmodule CodecTest do
  use ExUnit.Case
  alias Kiqside.{Job, Codec}

  defmodule Work do
    use Kiqside.Worker
    def perform(_), do: :ok
  end

  test "compressed arguments round trip with bounded decompression" do
    Application.put_env(:kiqside, :compress_above, 100)

    on_exit(fn ->
      for key <- [:compress_above, :max_payload_bytes], do: Application.delete_env(:kiqside, key)
    end)

    job = Job.new(Work, [String.duplicate("a", 100_000)])
    raw = Codec.encode!(job)
    assert byte_size(raw) < 1000
    assert {:ok, ^job} = Job.decode(raw)
    Application.put_env(:kiqside, :max_payload_bytes, 1000)
    assert {:error, :invalid_job} = Job.decode(raw)
  end
end
