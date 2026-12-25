defmodule Kiqside.History do
  @moduledoc "Recent outcomes without arguments, error text or metadata."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter

  def list(n \\ 100) when n in 1..1000 do
    with {:ok, rows} <- Adapter.command(["LRANGE", Config.key("history"), 0, n - 1]),
         do: {:ok, Enum.map(rows, &Jason.decode!/1)}
  end
end
