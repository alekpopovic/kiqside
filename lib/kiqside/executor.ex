defmodule Kiqside.Executor do
  @moduledoc false
  def run(job) do
    job.worker.perform(job.args)
  rescue
    error -> {:error, Exception.message(error)}
  catch
    kind, reason -> {:error, {kind, reason}}
  end
end
