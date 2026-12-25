defmodule Kiqside.Supervisor do
  @moduledoc false
  use Supervisor
  alias Kiqside.Config
  def start_link(opts), do: Supervisor.start_link(__MODULE__, :ok, opts)
  @impl true
  def init(:ok) do
    children =
      for {queues, n} <- Config.groups(), i <- 1..Config.count!(n) do
        [
          Kiqside.Storage.Redis.connection({queues, i}),
          Supervisor.child_spec({Kiqside.Processor, {queues, i}}, id: {queues, i})
        ]
      end

    Supervisor.init(List.flatten(children), strategy: :one_for_one)
  end
end
