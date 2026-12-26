defmodule Mix.Tasks.Kiqside.Setup do
  use Mix.Task
  @shortdoc "Generate queue configuration interactively"
  @moduledoc "Select a storage backend and default concurrency. Import config/kiqside.exs in your application."
  @impl true
  def run([]) do
    storage =
      case ask("Storage (redis/ets/postgres)", "redis") do
        "redis" ->
          ~s|redis_url: System.fetch_env!("REDIS_URL")|

        "ets" ->
          "storage: Kiqside.Storage.ETS"

        "postgres" ->
          repo = ask("Running Ecto repo", "MyApp.Repo")
          unless Regex.match?(~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/, repo), do: Mix.raise("Invalid repo")
          "storage: Kiqside.Storage.Postgres, repo: #{repo}"

        _ ->
          Mix.raise("Unknown backend")
      end

    {n, ""} = Integer.parse(ask("Concurrency", "5"))
    unless n in 1..1000, do: Mix.raise("Expected 1 to 1000")
    body = "import Config\nconfig :kiqside, queues: [default: #{n}], #{storage}\n"
    Mix.Generator.create_file("config/kiqside.exs", Code.format_string!(body))
  end

  defp ask(label, default) do
    case String.trim(Mix.shell().prompt("#{label} [#{default}]")) do
      "" -> default
      answer -> answer
    end
  end
end
