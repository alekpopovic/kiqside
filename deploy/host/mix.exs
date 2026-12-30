defmodule KiqsideHost.MixProject do
  use Mix.Project

  def project do
    [
      app: :kiqside_host,
      version: "8.0.0-rc.5",
      elixir: "~> 1.18",
      deps: [
        {:kiqside, path: "../..", override: true},
        {:kiqside_web, path: "../../kiqside_web"},
        {:phoenix, "~> 1.8.0"},
        {:bandit, "~> 1.6"},
        {:ecto_sql, "~> 3.15"},
        {:postgrex, "~> 0.23.1"},
        {:opentelemetry_api, "~> 1.3"},
        {:opentelemetry, "~> 1.5"},
        {:opentelemetry_exporter, "~> 1.8"},
        {:assent, "~> 0.4.0"},
        {:wax_, "~> 0.7.2"},
        {:nimble_totp, "~> 1.0"},
        {:jason, "~> 1.4"}
      ]
    ]
  end

  def application, do: [extra_applications: [:logger], mod: {KiqsideHost.Application, []}]
end
