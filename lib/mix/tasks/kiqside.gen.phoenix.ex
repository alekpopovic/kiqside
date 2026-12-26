defmodule Mix.Tasks.Kiqside.Gen.Phoenix do
  use Mix.Task
  @shortdoc "Generate an authenticated Phoenix dashboard mount"
  @moduledoc "Pass a host LiveView on_mount module. It must enforce admin access before granting entry."
  @impl true
  def run([auth]) do
    unless Regex.match?(~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/, auth),
      do: Mix.raise("Expected an on_mount module")

    Mix.Generator.create_file("lib/kiqside_routes.ex", """
    defmodule KiqsideRoutes do
      defmacro dashboard do
        quote do
          import Phoenix.LiveView.Router
          live_session :kiqside, on_mount: [{#{auth}, :require_admin}] do
            live "/jobs", Kiqside.Web
          end
        end
      end
    end
    """)

    Mix.shell().info(
      "Import KiqsideRoutes and call dashboard() in a browser scope without a module alias."
    )
  end
end
