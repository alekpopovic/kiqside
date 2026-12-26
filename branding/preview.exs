# Render the public preview from a deterministic fixture. No store connection.
rows =
  for i <- 1..60 do
    %{
      "status" => if(i in [6, 18, 40], do: "schedule", else: "ack"),
      "id" => "sample-#{i}",
      "worker" => "Mail.Digest",
      "duration_us" => round(55 + 25 * :math.sin(i / 3) + 15 * :math.cos(i) + rem(i * 71, 31))
    }
  end

queues =
  for {name, n} <- [{"high", 2}, {"default", 14}, {"low", 8}] do
    %{name: name, size: n, head_age: div(n, 4), paused: false}
  end

data = %{
  __changed__: nil,
  stats: %{active: 12, scheduled: 48, dead: 0, queues: queues},
  nodes: [1, 2, 3],
  history: rows,
  admin: true,
  controls: ~w(pause resume audit),
  manager: true,
  audit_actor: "demo",
  role: "admin",
  logout_form: "logout"
}

html = Kiqside.Web.render(data) |> Phoenix.HTML.Safe.to_iodata()

File.write!(System.fetch_env!("PREVIEW_HTML"), [
  "<!doctype html><meta charset=utf-8><body style='margin:0'>",
  html
])
