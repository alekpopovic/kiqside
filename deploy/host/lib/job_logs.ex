defmodule KiqsideHost.JobLogs do
  @moduledoc "Best-effort bounded export of job outcomes to the private Loki service."
  use GenServer

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def init(_) do
    if Application.get_env(:kiqside_host, :logs, false) do
      events = for e <- [:stop, :dead, :reschedule], do: [:kiqside, :job, e]
      :telemetry.detach(__MODULE__)
      :ok = :telemetry.attach_many(__MODULE__, events, &__MODULE__.event/4, self())
      Process.send_after(self(), :flush, 2000)
      {:ok, []}
    else
      :ignore
    end
  end

  def event([_, _, e], m, j, pid) do
    with {:message_queue_len, n} when n < 1000 <- Process.info(pid, :message_queue_len) do
      send(pid, {:entry, Kiqside.Logs.data(e, j, m)})
    end
  end

  def handle_info({:entry, row}, rows) do
    if length(rows) < 1000,
      do:
        {:noreply,
         [[Integer.to_string(System.system_time(:nanosecond)), Jason.encode!(row)] | rows]},
      else: {:noreply, rows}
  end

  def handle_info(:flush, rows) do
    if rows != [] do
      body =
        Jason.encode!(%{
          streams: [
            %{
              stream: %{service_name: "kiqside", node: System.get_env("HOSTNAME", "worker")},
              values: Enum.reverse(rows)
            }
          ]
        })

      :httpc.request(
        :post,
        {~c"http://loki:3100/loki/api/v1/push", [], ~c"application/json", body},
        [timeout: 1500, autoredirect: false],
        []
      )
    end

    Process.send_after(self(), :flush, 2000)
    {:noreply, []}
  end
end
