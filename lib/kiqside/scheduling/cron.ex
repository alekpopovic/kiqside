defmodule Kiqside.Cron do
  @moduledoc false
  use GenServer
  require Logger
  alias Crontab.CronExpression.Parser
  alias Crontab.DateChecker
  def start_link(entries), do: GenServer.start_link(__MODULE__, entries)
  @impl true
  def init({id, entries}) do
    Kiqside.Tenant.bind(id)
    {:ok, Enum.map(entries, &parse/1), 0}
  end

  def parse({expr, worker, args, opts} = entry) do
    %{reboot: false} = expression = Parser.parse!(expr)
    id = Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(entry)))
    {expression, id, worker, args, opts}
  end

  @impl true
  def handle_info(:timeout, entries) do
    now = DateTime.utc_now()

    Enum.each(entries ++ Kiqside.Calendar.entries(), fn entry ->
      case tick(entry, now) do
        {:error, :duplicate} -> :ok
        {:error, reason} -> Logger.warning("Cron enqueue failed: #{inspect(reason)}")
        _ -> :ok
      end
    end)

    {:noreply, entries, 5000}
  end

  def tick({expression, id, worker, args, opts}, now) do
    if Kiqside.Runtime.get("cron:" <> id) != false and DateChecker.matches_date?(expression, now) do
      Kiqside.Client.cron(worker, args, opts, "cron:#{id}:#{div(DateTime.to_unix(now), 60)}")
    end
  end
end
