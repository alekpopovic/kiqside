# docker compose up -d redis
# elixir examples/phoenix.exs
# curl -X POST http://localhost:4000/jobs
Mix.install(
  [
    {:kiqside, path: Path.expand("..", __DIR__)},
    {:phoenix, "~> 1.8"},
    {:bandit, "~> 1.6"}
  ],
  config: [kiqside: [queues: [default: 2], namespace: "demo"]]
)

defmodule Demo.Worker do
  use Kiqside.Worker

  def perform([id]) do
    IO.puts("Processed #{id}")
    :ok
  end
end

defmodule Demo.Controller do
  use Phoenix.Controller, formats: [:json]

  def metrics(conn, _) do
    case Kiqside.Metrics.prometheus() do
      {:ok, body} -> conn |> put_resp_content_type("text/plain") |> send_resp(200, body)
      _ -> send_resp(conn, 503, "Unavailable")
    end
  end

  def create(conn, _) do
    case Demo.Worker.enqueue([System.unique_integer([:positive])]) do
      {:ok, job} -> conn |> put_status(202) |> json(%{id: job.id})
      {:error, _} -> send_resp(conn, 503, "Unavailable")
    end
  end
end

defmodule Demo.Router do
  use Phoenix.Router
  get("/metrics", Demo.Controller, :metrics)
  post("/jobs", Demo.Controller, :create)
end

{:ok, _} = Bandit.start_link(plug: Demo.Router, ip: {127, 0, 0, 1}, port: 4000)
Process.sleep(:infinity)
