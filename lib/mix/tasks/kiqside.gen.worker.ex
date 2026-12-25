defmodule Mix.Tasks.Kiqside.Gen.Worker do
  use Mix.Task
  @shortdoc "Generate a worker and test"
  @moduledoc "Run mix kiqside.gen.worker MyApp.EmailWorker"
  @impl true
  def run([name]) do
    unless Regex.match?(~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/, name),
      do: Mix.raise("Invalid worker module")

    path = Macro.underscore(name)

    Mix.Generator.create_file("lib/#{path}.ex", """
    defmodule #{name} do
      use Kiqside.Worker

      @impl true
      def perform(_args), do: :ok
    end
    """)

    Mix.Generator.create_file("test/#{path}_test.exs", """
    defmodule #{name}Test do
      use ExUnit.Case
      use Kiqside.Testing, mode: :manual

      test "executes a queued job" do
        {:ok, _} = #{name}.enqueue([])
        assert :ok = perform_job(#{name})
      end
    end
    """)
  end

  def run(_), do: Mix.raise("Expected a module name")
end
