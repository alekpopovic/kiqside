defmodule Mix.Tasks.Kiqside.Gen.Saga do
  @moduledoc false
  use Mix.Task
  @shortdoc "Generate a Kiqside saga module"
  @impl true
  def run([name]) do
    unless Regex.match?(~r/^[A-Z][a-zA-Z0-9_]*([.][A-Z][a-zA-Z0-9_]*)*$/, name),
      do: Mix.raise("Invalid module")

    Mix.Generator.create_file("lib/#{Macro.underscore(name)}.ex", """
    defmodule #{name} do
      def enqueue(id, reserve, release, charge, refund) do
        Kiqside.Saga.enqueue([{reserve, [id], release, [id]}, {charge, [id], refund, [id]}])
      end
    end
    """)
  end
end
