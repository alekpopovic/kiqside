defmodule Kiqside.Supervisor do
  @moduledoc false
  use Supervisor
  alias Kiqside.Config

  def start_link(id),
    do: Supervisor.start_link(__MODULE__, id, name: Kiqside.Tenant.supervisor(id))

  @impl true
  def init(id) do
    Kiqside.Tenant.bind(id)

    children =
      for {queues, n} <- Config.static_groups(), i <- 1..Config.count!(n) do
        Supervisor.child_spec({Kiqside.Processor, {id, queues}},
          id: {queues, i},
          shutdown: Config.get(:shutdown_timeout, 15_000) + 6000
        )
      end

    Supervisor.init(children, strategy: :one_for_one)
  end

  def scale(queue, target) when is_integer(target) and target >= 0 do
    group = [to_string(queue)]

    if Enum.any?(Config.groups(), fn {queues, _} -> queues == group end) do
      :global.trans({{__MODULE__, group}, self()}, fn -> resize(group, target) end, [node()])
    else
      {:error, :dedicated_queue_required}
    end
  end

  defp resize(group, target) do
    current =
      for {{^group, i}, _, _, _} <- Supervisor.which_children(Kiqside.Tenant.supervisor()), do: i

    excess = Enum.drop(Enum.sort(current), target)

    for i <- excess do
      :ok = Supervisor.terminate_child(Kiqside.Tenant.supervisor(), {group, i})
      :ok = Supervisor.delete_child(Kiqside.Tenant.supervisor(), {group, i})
    end

    for i <- 1..target//1, i not in current do
      spec =
        Supervisor.child_spec({Kiqside.Processor, {Kiqside.Tenant.current(), group}},
          id: {group, i},
          shutdown: Config.get(:shutdown_timeout, 15_000) + 6000
        )

      {:ok, _} = Supervisor.start_child(Kiqside.Tenant.supervisor(), spec)
    end

    {:ok, target}
  end
end
