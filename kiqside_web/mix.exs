defmodule KiqsideWeb.MixProject do
  use Mix.Project

  def project do
    [
      app: :kiqside_web,
      version: "8.0.0-rc.3",
      elixir: "~> 1.18",
      description: "LiveView monitoring dashboard for Kiqside",
      package: [licenses: ["MIT"], links: %{"GitHub" => "https://github.com/alekpopovic/kiqside"}],
      deps: [kiqside(), {:phoenix_live_view, ">= 1.1.0 and < 1.3.0"}]
    ]
  end

  defp kiqside do
    if Mix.env() == :prod or not File.exists?(Path.expand("../lib/kiqside.ex", __DIR__)) do
      {:kiqside, "~> 8.0.0-rc.3"}
    else
      {:kiqside, path: ".."}
    end
  end
end
