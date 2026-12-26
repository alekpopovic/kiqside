defmodule Kiqside.Schema do
  @moduledoc "Required fields in the single map argument, checked before enqueue and execution."
  def validate(worker, args) do
    opts =
      if function_exported?(worker, :__kiqside_options__, 0),
        do: worker.__kiqside_options__(),
        else: []

    case opts[:args_schema] do
      nil -> :ok
      schema -> check(schema, args)
    end
  end

  defp check(schema, [map]) when is_map(map) do
    valid =
      Keyword.keyword?(schema) and
        Enum.all?(schema, fn {key, type} ->
          matches?(Map.get(map, Atom.to_string(key), Map.get(map, key)), type)
        end)

    if valid, do: :ok, else: {:error, :invalid_args}
  end

  defp check(_, _), do: {:error, :invalid_args}
  defp matches?(v, :integer), do: is_integer(v)
  defp matches?(v, :string), do: is_binary(v)
  defp matches?(v, :boolean), do: is_boolean(v)
  defp matches?(v, :number), do: is_number(v)
  defp matches?(v, :list), do: is_list(v)
  defp matches?(v, :map), do: is_map(v)
  defp matches?(_, _), do: false
end
