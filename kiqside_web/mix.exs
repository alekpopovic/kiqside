defmodule KiqsideWeb.MixProject do
  use Mix.Project

  def project do
    [
      app: :kiqside_web,
      version: "2.0.0",
      elixir: "~> 1.18",
      description: "LiveView monitoring dashboard for Kiqside",
      package: [licenses: ["MIT"], links: %{"GitHub" => "https://github.com/alekpopovic/kiqside"}],
      deps: [kiqside(), {:phoenix_live_view, "~> 1.1.0"}]
    ]
  end

  defp kiqside do
    if Mix.env() == :prod or not File.exists?(Path.expand("../lib/kiqside.ex", __DIR__)) do
      {:kiqside, "~> 2.0"}
    else
      {:kiqside, path: ".."}
    end
  end
end
