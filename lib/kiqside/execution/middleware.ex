defmodule Kiqside.Middleware do
  @moduledoc "Wrap worker execution. Middleware may update the job, call next.(job) or return a worker result."
  alias Kiqside.Job
  @callback call(Job.t(), (Job.t() -> term())) :: term()
  def run(job) do
    steps = Kiqside.Config.get(:middleware, [])

    chain =
      Enum.reduce(Enum.reverse(steps), &perform/1, fn module, next ->
        fn current -> module.call(current, next) end
      end)

    chain.(job)
  end

  defp perform(job), do: job.worker.perform(job.args)
end
