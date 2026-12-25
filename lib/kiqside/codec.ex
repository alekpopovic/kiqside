defmodule Kiqside.Codec do
  @moduledoc false
  alias Kiqside.Config

  def encode(job) do
    args = Jason.encode!(job.args)

    packed =
      if byte_size(args) >= Config.get(:compress_above, :infinity),
        do: %{"z" => Base.encode64(:zlib.compress(args))},
        else: job.args

    Jason.encode(%{job | args: packed})
  end

  def encode!(job) do
    {:ok, raw} = encode(job)
    raw
  end

  def unpack(%{"args" => %{"z" => encoded}} = data) do
    z = :zlib.open()

    try do
      :ok = :zlib.inflateInit(z)
      args = inflate(z, Base.decode64!(encoded), Config.get(:max_payload_bytes, 1_048_576), [])
      %{data | "args" => Jason.decode!(args)}
    after
      :zlib.close(z)
    end
  end

  def unpack(data), do: data

  defp inflate(z, input, limit, acc) do
    {status, block} = :zlib.safeInflate(z, input)
    remaining = limit - IO.iodata_length(block)
    if remaining < 0, do: raise(ArgumentError)

    if status == :finished,
      do: Enum.reverse([block | acc]),
      else: inflate(z, <<>>, remaining, [block | acc])
  end
end
