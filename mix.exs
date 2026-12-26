defmodule Kiqside.MixProject do
  use Mix.Project

  def project do
    [
      app: :kiqside,
      version: "8.0.0-rc.2",
      name: "Kiqside",
      description:
        "Redis, ETS and PostgreSQL background jobs for Elixir with leased execution, retries and scheduling",
      source_url: "https://github.com/alekpopovic/kiqside",
      docs: [
        main: "readme",
        extras: [
          "README.md",
          "UPGRADING.md",
          "OPERATIONS.md",
          "ARCHITECTURE.md",
          "MIGRATION.md",
          "BENCHMARKS.md",
          "CHANGELOG.md"
        ]
      ],
      package: [
        files:
          ~w(lib priv mix.exs README.md UPGRADING.md OPERATIONS.md ARCHITECTURE.md MIGRATION.md BENCHMARKS.md CHANGELOG.md SECURITY.md LICENSE .formatter.exs),
        licenses: ["MIT"],
        links: %{"GitHub" => "https://github.com/alekpopovic/kiqside"}
      ],
      dialyzer: [plt_add_apps: [:mix]],
      test_coverage: [summary: [threshold: 95]],
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto, :inets, :ssl],
      mod: {Kiqside.Application, []}
    ]
  end

  defp deps do
    [
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:benchee, "~> 1.3", only: [:dev, :test], runtime: false},
      {:stream_data, "~> 1.2", only: :test},
      {:muzak, "~> 1.1", only: :test, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ecto_sql, "~> 3.15", optional: true},
      {:postgrex, "~> 0.23.1", optional: true},
      {:opentelemetry_api, "~> 1.3", optional: true},
      {:crontab, "~> 1.1.14"},
      {:telemetry, "~> 1.3"},
      {:redix, "~> 1.2"},
      {:jason, "~> 1.4"}
    ]
  end
end
