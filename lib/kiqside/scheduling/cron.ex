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
    {:ok, _} = local_time(DateTime.utc_now(), opts)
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
    with {:ok, local} <- local_time(now, opts),
         true <- Kiqside.Runtime.get("cron:" <> id) != false,
         true <- DateChecker.matches_date?(expression, local) do
      Kiqside.Client.cron(
        worker,
        args,
        Keyword.delete(opts, :timezone),
        "cron:#{id}:#{div(DateTime.to_unix(now), 60)}"
      )
    else
      false -> nil
      error -> error
    end
  end

  @doc "Use the configured Elixir time zone database. Fall-back minutes have distinct UTC slots."
  def local_time(now, opts) do
    case Keyword.get(opts, :timezone) do
      nil -> {:ok, now}
      zone when is_binary(zone) -> DateTime.shift_zone(now, zone)
      _ -> {:error, :invalid_timezone}
    end
  end
end
