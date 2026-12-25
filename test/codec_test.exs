defmodule CodecTest do
  use ExUnit.Case
  alias Kiqside.{Codec, Job}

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

  test "AEAD binds arguments to the tenant, job and worker" do
    Application.put_env(:kiqside, :encryption_key, :crypto.strong_rand_bytes(32))
    on_exit(fn -> Application.delete_env(:kiqside, :encryption_key) end)
    job = Job.new(Work, ["secret"])
    raw = Codec.encode!(job)
    refute raw =~ "secret"
    assert {:ok, ^job} = Job.decode(raw)
    assert {:error, :invalid_job} = Job.decode(String.replace(raw, job.id, "other"))
    assert {:error, :invalid_job} = Kiqside.Tenant.run("east", fn -> Job.decode(raw) end)
    assert {:error, :invalid_job} = Job.decode(Jason.encode!(job))
  end

  test "accept versionless jobs and reject unknown future schemas" do
    job = Job.new(Work, [])
    data = Codec.encode!(job) |> Jason.decode!()
    assert {:ok, ^job} = Job.decode(Jason.encode!(Map.delete(data, "version")))
    assert {:error, :invalid_job} = Job.decode(Jason.encode!(Map.put(data, "version", 99)))
  end

  test "rotation reads old key IDs and new jobs use the active key" do
    on_exit(fn -> for k <- [:active_key, :keyring], do: Application.delete_env(:kiqside, k) end)
    keys = %{"a" => :crypto.strong_rand_bytes(32), "b" => :crypto.strong_rand_bytes(32)}
    Application.put_env(:kiqside, :keyring, keys)
    Application.put_env(:kiqside, :active_key, "a")
    j = Job.new(Work, [42])
    raw = Codec.encode!(j)
    Application.put_env(:kiqside, :active_key, "b")
    assert :ok = Kiqside.Config.validate!()
    assert {:ok, ^j} = Job.decode(raw)
    assert Jason.decode!(Codec.encode!(j))["args"]["kid"] == "b"
    Application.put_env(:kiqside, :keyring, Map.delete(keys, "a"))
    assert {:error, :invalid_job} = Job.decode(raw)
  end
end
