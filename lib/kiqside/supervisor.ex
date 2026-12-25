defmodule Kiqside.Supervisor do
  @moduledoc false
  use Supervisor
  alias Kiqside.Config

  def start_link(opts),
    do: Supervisor.start_link(__MODULE__, :ok, Keyword.put_new(opts, :name, __MODULE__))

  @impl true
  def init(:ok) do
    children =
      for {queues, n} <- Config.groups(), i <- 1..Config.count!(n) do
        Supervisor.child_spec({Kiqside.Processor, queues},
          id: {queues, i},
          shutdown: Config.get(:shutdown_timeout, 15_000) + 6000
        )
      end

    Supervisor.init(children, strategy: :one_for_one)
  end
end
