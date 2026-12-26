defmodule Kiqside.Codec do
  @moduledoc false
  alias Kiqside.Config

  def prepared(job, plain) do
    if Config.get(:compress_above, nil) || current(), do: pack(job), else: {:ok, plain}
  end

  def encode(job) do
    if Config.get(:compress_above, nil) || current() do
      pack(job)
    else
      Jason.encode(job)
    end
  end

  defp pack(job) do
    args = Jason.encode!(job.args)

    packed =
      if byte_size(args) >= Config.get(:compress_above, :infinity),
        do: %{"z" => Base.encode64(:zlib.compress(args))},
        else: job.args

    case current() do
      nil ->
        Jason.encode(%{job | args: packed})

      {kid, key} ->
        iv = :crypto.strong_rand_bytes(12)
        aad = Jason.encode!([Config.key(""), job.id, job.worker, job.queue])

        {cipher, tag} =
          :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, Jason.encode!(packed), aad, true)

        Jason.encode(%{
          job
          | args: %{"sealed" => Base.encode64(iv <> tag <> cipher), "kid" => kid},
            last_error: if(job.last_error, do: "redacted")
        })
    end
  end

  def encode!(job) do
    {:ok, raw} = encode(job)
    raw
  end

  def unpack(%{"args" => %{"sealed" => encoded}} = data) do
    <<iv::binary-size(12), tag::binary-size(16), cipher::binary>> = Base.decode64!(encoded)
    aad = Jason.encode!([Config.key(""), data["id"], data["worker"], data["queue"]])

    plain =
      :crypto.crypto_one_time_aead(
        :aes_256_gcm,
        decryption_key(data["args"]["kid"]),
        iv,
        cipher,
        aad,
        tag,
        false
      )

    unpack_plain(%{data | "args" => Jason.decode!(plain)})
  end

  def unpack(data) do
    if current(), do: raise(ArgumentError)
    unpack_plain(data)
  end

  defp unpack_plain(%{"args" => %{"z" => encoded}} = data) do
    z = :zlib.open()

    try do
      :ok = :zlib.inflateInit(z)
      args = inflate(z, Base.decode64!(encoded), Config.get(:max_payload_bytes, 1_048_576), [])
      %{data | "args" => Jason.decode!(args)}
    after
      :zlib.close(z)
    end
  end

  defp unpack_plain(data), do: data

  defp inflate(z, input, limit, acc) do
    {status, block} = :zlib.safeInflate(z, input)
    remaining = limit - IO.iodata_length(block)
    if remaining < 0, do: raise(ArgumentError)

    if status == :finished,
      do: Enum.reverse([block | acc]),
      else: inflate(z, <<>>, remaining, [block | acc])
  end

  defp current do
    case Config.get(:active_key, nil) do
      nil -> if key = Config.get(:encryption_key, nil), do: {nil, key}
      id -> {id, Map.fetch!(Config.get(:keyring, %{}), id)}
    end
  end

  defp decryption_key(nil), do: Config.get(:encryption_key, nil)
  defp decryption_key(id), do: Map.fetch!(Config.get(:keyring, %{}), id)
end
