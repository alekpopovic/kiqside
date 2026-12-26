defmodule Kiqside.CLI do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Import
  @compile {:no_warn_undefined, Import}
  @compile {:no_warn_undefined, Kiqside.Outbox}
  alias Kiqside.Storage.Adapter

  def run("install", []) do
    Mix.Generator.create_file("config/kiqside.exs", """
    import Config
    config :kiqside, queues: [default: 5], redis_url: System.get_env("REDIS_URL", "redis://localhost:6379")
    """)

    Mix.shell().info("Add import_config \"kiqside.exs\" to config/config.exs")
  end

  def run("gen.workflow", [name]) do
    unless Regex.match?(~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/, name),
      do: Mix.raise("Invalid workflow module")

    Mix.Generator.create_file("lib/#{Macro.underscore(name)}.ex", """
    defmodule #{name} do
      def enqueue(first, last, args) do
        Kiqside.Workflow.enqueue([
          {:first, first, args, []},
          {:last, last, args, [after: [:first]]}
        ])
      end
    end
    """)
  end

  def run("gen.plugin", [name]) do
    unless Regex.match?(~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/, name), do: Mix.raise("Invalid module")

    Mix.Generator.create_file("lib/#{Macro.underscore(name)}.ex", """
    defmodule #{name} do
      use GenServer
      def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
      @impl true
      def init(opts) do
        :telemetry.detach(__MODULE__)
        :ok = :telemetry.attach(__MODULE__, [:kiqside, :job, :stop], &__MODULE__.event/4, self())
        {:ok, %{opts: opts, completed: 0}}
      end
      def event(_,_,_,pid), do: send(pid, :completed)
      @impl true
      def handle_info(:completed,state), do: {:noreply, Map.update!(state,:completed,&(&1+1))}
      @impl true
      def terminate(_, _), do: :telemetry.detach(__MODULE__)
    end
    """)
  end

  def run(cmd, args) do
    Mix.Task.run("loadpaths")
    Mix.Task.run("app.config")
    Application.put_env(:kiqside, :storage_only, true)
    Application.ensure_all_started(:kiqside) |> verify()

    if Kiqside.Storage.backend() == Kiqside.Storage.Postgres or cmd in ["outbox", "cleanup"] do
      repo =
        if cmd in ["outbox", "cleanup"],
          do: outbox_repo(),
          else: Application.fetch_env!(:kiqside, :repo)

      Application.ensure_all_started(:ecto_sql)
      Application.ensure_all_started(:postgrex)
      unless Process.whereis(repo), do: verify(repo.start_link())
    end

    result =
      case System.get_env("KIQSIDE_TENANT") do
        nil -> execute(cmd, args)
        tenant -> Kiqside.Tenant.run(tenant, fn -> execute(cmd, args) end)
      end

    value = verify(result)

    Mix.shell().info(
      if cmd == "metrics", do: value, else: inspect(value, pretty: true, limit: :infinity)
    )
  end

  defp outbox_repo,
    do: Config.get(:outbox_repo, Config.get(:repo, nil)) || Mix.raise("Set :repo or :outbox_repo")

  defp verify({:error, reason}), do: Mix.raise(inspect(reason))
  defp verify({:ok, result}), do: result
  defp verify(result), do: result
  def execute("workflows", []), do: Kiqside.Flow.list()
  def execute("workflows", [id]), do: Kiqside.Flow.status(id)

  def execute("workers", []),
    do: %{registered: Config.get(:workers, []), active: Kiqside.Insights.snapshot().active}

  def execute("outbox", []), do: Kiqside.Outbox.list(outbox_repo())

  def execute("cleanup", []),
    do: Kiqside.Outbox.prune(outbox_repo(), Config.get(:outbox_retention, 604_800))

  def execute("metrics", []), do: Kiqside.Metrics.prometheus()
  def execute("health", []), do: Kiqside.stats()

  def execute("config", []),
    do: %{
      backend: Kiqside.Storage.backend(),
      queues: Config.groups(),
      batch_size: Config.get(:batch_size, 1),
      limits: Kiqside.Admission.limit()
    }

  def execute("profile", []) do
    with {:ok, history} <- Kiqside.History.list(1000),
         do:
           {:ok,
            Map.put(Kiqside.Insights.summarize(history), :beam_bytes, :erlang.memory(:total))}
  end

  def execute("stats", []), do: Kiqside.stats()
  def execute("queues", []), do: with({:ok, s} <- Kiqside.stats(), do: {:ok, s.queues})
  def execute("jobs", []), do: Kiqside.History.list()
  def execute("retry", [id]), do: Kiqside.retry_dead(id)
  def execute("cancel", [id]), do: Kiqside.cancel(id)
  def execute("pause", [q]), do: Kiqside.pause(q)
  def execute("resume", [q]), do: Kiqside.resume(q)

  def execute("migrate", []) do
    case Kiqside.Storage.backend() do
      Kiqside.Storage.Postgres ->
        Import.run(Application.fetch_env!(:kiqside, :repo))

      Kiqside.Storage.RedisBackend ->
        Enum.map(Kiqside.Migration.run(), fn {k, v} -> {k, verify(v)} end)

      _ ->
        :no_migration
    end
  end

  def execute("doctor", ["--full"]), do: Kiqside.Tools.doctor()
  def execute("top", []), do: Kiqside.Tools.top()
  def execute("inspect", [id]), do: Kiqside.Tools.inspect_job(id)
  def execute("replay", [id]), do: Kiqside.retry_dead(id)
  def execute("replay", [flow, step]), do: Kiqside.Flow.replay(flow, step)
  def execute("export", [path, "--include-args" | ids]), do: Kiqside.Tools.export(path, ids)

  def execute("doctor", []) do
    :ok = Config.validate!()

    case Kiqside.Storage.backend() do
      Kiqside.Storage.RedisBackend -> Adapter.command(["PING"])
      backend -> with {:ok, _} <- backend.stats(), do: {:ok, "PONG"}
    end
  end

  def execute("benchmark", []) do
    times =
      for _ <- 1..100 do
        {us, {:ok, "PONG"}} = :timer.tc(fn -> execute("doctor", []) end)
        us
      end
      |> Enum.sort()

    Map.new([50, 95, 99], fn p -> {p, Enum.at(times, p - 1)} end)
  end

  def execute("dead", []) do
    result =
      case Kiqside.Storage.backend() do
        Kiqside.Storage.RedisBackend -> Adapter.command(["LRANGE", Config.key("dead"), 0, 99])
        backend -> backend.dead()
      end

    with {:ok, rows} <- result do
      for row <- rows,
          {:ok, %{} = job} <- [Jason.decode(row)],
          do: Map.take(job, ~w(id worker queue failed_at retry_count))
    end
  end

  def execute(cmd, _), do: Mix.raise("Invalid arguments for kiqside.#{cmd}")
end

for cmd <-
      ~w(install gen.plugin top inspect replay export gen.workflow workflows workers outbox cleanup metrics health config profile stats queues jobs retry cancel pause resume dead migrate doctor benchmark) do
  defmodule Module.concat(Mix.Tasks, "Kiqside." <> Macro.camelize(String.replace(cmd, ".", "/"))) do
    use Mix.Task
    @cmd cmd
    @shortdoc "Kiqside #{@cmd}"
    @impl true
    def run(args), do: Kiqside.CLI.run(@cmd, args)
  end
end
