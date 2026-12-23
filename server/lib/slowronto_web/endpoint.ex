# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# endpoint.ex
# The front door of the site, every web request goes through these steps in order

defmodule SlowrontoWeb.Endpoint do
  # make this the web server for our app
  use Phoenix.Endpoint, otp_app: :slowronto

  # where browsers open their live connection
  socket "/socket", SlowrontoWeb.BrowserSocket, websocket: true, longpoll: false

  # send files like the CSS and JavaScript straight from disk
  plug Plug.Static,
    at: "/",
    from: :slowronto,
    gzip: not code_reloading?,
    only: SlowrontoWeb.static_paths(),
    raise_on_missing_only: code_reloading?

  # only while developing
  if code_reloading? do
    # the connection that tells the browser to refresh
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    # adds the refresh code to our pages
    plug Phoenix.LiveReloader
    # compiles changed files before each request
    plug Phoenix.CodeReloader
    # warns us if the database is missing tables
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :slowronto
  end

  # give each request an id so we can find it in the logs
  plug Plug.RequestId
  # time each request for the logs
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  # read the data sent with a request
  plug Plug.Parsers,
    parsers: [:urlencoded, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  # answer requests that only want the headers
  plug Plug.Head
  # find the right page
  plug SlowrontoWeb.Router
end
