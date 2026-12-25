defmodule Mix.Tasks.Kiqside.Gen.Middleware do
  @moduledoc false
  use Mix.Task
  @shortdoc "Generate a Kiqside middleware module"
  @impl true
  def run([name]) do
    unless Regex.match?(~r/^[A-Z][a-zA-Z0-9_]*([.][A-Z][a-zA-Z0-9_]*)*$/, name),
      do: Mix.raise("Invalid module")

    Mix.Generator.create_file("lib/#{Macro.underscore(name)}.ex", """
    defmodule #{name} do
      @behaviour Kiqside.Middleware
      @impl true
      def call(job, next), do: next.(job)
    end
    """)
  end
end
