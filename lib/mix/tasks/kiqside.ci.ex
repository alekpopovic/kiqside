defmodule Mix.Tasks.Kiqside.Ci do
  use Mix.Task
  @shortdoc "Run local repository checks using isolated test databases"
  @moduledoc "Run mix kiqside.ci from the repository root with REDIS_URL and KIQ_TEST_PG set."
  @impl true
  def run(args) do
    Mix.shell().cmd("bash scripts/check.sh " <> mode(args)) == 0 || Mix.raise("Checks failed")
  end

  defp mode([]), do: ""
  defp mode(["--integration"]), do: "--integration"
  defp mode(_), do: Mix.raise("Expected optional --integration")
end
