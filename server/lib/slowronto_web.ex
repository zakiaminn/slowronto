# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# slowronto_web.ex
# Shared setup for the web files, so each one can just say "use SlowrontoWeb"

defmodule SlowrontoWeb do
  # leave this module out of the generated docs
  @moduledoc false

  # files and folders the browser may download directly
  def static_paths, do: ~w(assets fonts images favicon.ico robots.txt)

  # setup for the router
  def router do
    quote do
      # make it a Phoenix router
      use Phoenix.Router, helpers: false

      # tools for working with a web request
      import Plug.Conn
      # tools for sending pages
      import Phoenix.Controller
    end
  end

  # setup for live channels
  def channel do
    quote do
      # make it a Phoenix channel, and do not write a log line for every visitor
      use Phoenix.Channel, log_join: false
    end
  end

  # setup for controllers
  def controller do
    quote do
      # make it a controller that can send pages or JSON
      use Phoenix.Controller, formats: [:html, :json]

      # tools for working with a web request
      import Plug.Conn

      # checks our links when compiling
      unquote(verified_routes())
    end
  end

  # setup for HTML pages
  def html do
    quote do
      # lets us write HTML templates
      use Phoenix.Component

      # checks our links when compiling
      unquote(verified_routes())
    end
  end

  # lets us write ~p"/path" and get a warning if the page does not exist
  def verified_routes do
    quote do
      # tell it where our pages and files are listed
      use Phoenix.VerifiedRoutes,
        endpoint: SlowrontoWeb.Endpoint,
        router: SlowrontoWeb.Router,
        statics: SlowrontoWeb.static_paths()
    end
  end

  # runs when a file says "use SlowrontoWeb, :something"
  defmacro __using__(which) when is_atom(which) do
    # call the function above with that name
    apply(__MODULE__, which, [])
  end
end
