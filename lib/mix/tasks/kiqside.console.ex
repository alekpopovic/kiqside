defmodule Mix.Tasks.Kiqside.Console do
  use Mix.Task
  @shortdoc "Operate queues interactively"
  @moduledoc "Run operator commands with the current project and KIQSIDE_TENANT. Type quit to exit."
  @impl true
  def run([]) do
    Mix.shell().info("stats, queues, jobs, dead, workflows, pause, resume, cancel, retry or quit")
    loop()
  end

  defp loop do
    case IO.gets("kiqside> ") do
      line when is_binary(line) ->
        case String.split(line) do
          ["quit"] ->
            :ok

          [cmd | args]
          when cmd in ~w(stats queues jobs dead workflows pause resume cancel retry) ->
            execute(cmd, args)
            loop()

          _ ->
            Mix.shell().error("Unknown command")
            loop()
        end

      _ ->
        :ok
    end
  end

  defp execute(cmd, args) do
    if cmd not in ~w(retry cancel pause resume) or
         Mix.shell().yes?("Confirm #{cmd} #{Enum.join(args)}?"),
       do: Kiqside.CLI.run(cmd, args)
  rescue
    e in Mix.Error -> Mix.shell().error(e.message)
  end
end
