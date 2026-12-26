defmodule Kiqside.Payload do
  @moduledoc false
  alias Kiqside.Config

  def validate(job) do
    with {:ok, _} <- checked_json(job), do: {:ok, job}
  end

  def checked_json(job) do
    with {:ok, json} <- Jason.encode(job) do
      cond do
        byte_size(json) > Config.get(:max_payload_bytes, 1_048_576) ->
          {:error, :payload_too_large}

        deep?(Jason.decode!(json), Config.get(:max_depth, 64)) ->
          {:error, :payload_too_deep}

        true ->
          {:ok, json}
      end
    end
  end

  defp deep?(map, n) when is_map(map), do: deep?(Map.values(map), n)
  defp deep?(list, n) when is_list(list), do: n <= 0 or Enum.any?(list, &deep?(&1, n - 1))
  defp deep?(_, _), do: false
end
