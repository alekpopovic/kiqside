defmodule Kiqside.Alerts do
  @moduledoc "Send queue threshold events to configured HTTPS webhook, Slack or Discord endpoints. Delivery is best effort."
  alias Kiqside.Config

  def publish(queue, depth) do
    for {type, url} <- Config.get(:alert_endpoints, []) do
      tenant = Kiqside.Tenant.current()
      body = payload(type, queue, depth, tenant)
      Task.Supervisor.start_child(Kiqside.Tasks, fn -> deliver(url, body) end)
    end

    :ok
  end

  def payload(:webhook, q, n, t), do: %{queue: q, depth: n, tenant: t}
  def payload(:slack, q, n, t), do: %{text: message(q, n, t), mrkdwn: false}
  def payload(:discord, q, n, t), do: %{content: message(q, n, t), allowed_mentions: %{parse: []}}
  defp message(q, n, t), do: "Kiqside queue #{q} has #{n} pending jobs in #{t || "default"}."

  def outcome(event, job) do
    if url = Config.get(:job_webhook, nil) do
      payload = %{
        id: job.id,
        queue: job.queue,
        event: event,
        attempt: job.retry_count,
        tenant: Kiqside.Tenant.current()
      }

      Task.Supervisor.start_child(Kiqside.Webhooks, fn -> deliver(url, payload) end)
    end
  end

  defp deliver(url, body) do
    opts = [
      timeout: 5000,
      connect_timeout: 2000,
      autoredirect: false,
      ssl: :httpc.ssl_verify_host_options(true)
    ]

    case :httpc.request(
           :post,
           {String.to_charlist(url), [], ~c"application/json", Jason.encode!(body)},
           opts,
           []
         ) do
      {:ok, {{_, code, _}, _, _}} when code in 200..299 -> :ok
      _ -> :telemetry.execute([:kiqside, :alert, :failure], %{count: 1}, %{})
    end
  rescue
    _ -> :telemetry.execute([:kiqside, :alert, :failure], %{count: 1}, %{})
  end
end
