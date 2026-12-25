defmodule Kiqside.MixProject do
  use Mix.Project

  def project do
    [
      app: :kiqside,
      version: "0.4.0",
      name: "Kiqside",
      description:
        "Redis-backed background jobs for Elixir with leased execution, retries and scheduling",
      source_url: "https://github.com/alekpopovic/kiqside",
      docs: [main: "readme", extras: ["README.md"]],
      package: [licenses: ["MIT"], links: %{"GitHub" => "https://github.com/alekpopovic/kiqside"}],
      test_coverage: [summary: [threshold: 80]],
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {Kiqside.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:crontab, "~> 1.1.14"},
      {:telemetry, "~> 1.3"},
      {:redix, "~> 1.2"},
      {:jason, "~> 1.4"}
    ]
  end
end
