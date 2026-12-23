# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# endpoint.ex
# The front door of the site, every web request goes through these steps in order

defmodule SlowrontoWeb.Endpoint do
  # make this the web server for our app
  use Phoenix.Endpoint, otp_app: :slowronto

  # has the safe headers that Phoenix recommends
  import Phoenix.Controller, only: [put_secure_browser_headers: 2]

  # where browsers open their live connection
  # they only send tiny messages to join and to stay connected, so take nothing bigger than 1000 bytes
  # the normal limit is 10 MB, and a few strangers could fill the memory with that
  socket "/socket", SlowrontoWeb.BrowserSocket, websocket: [max_frame_size: 1000], longpoll: false

  # everything we send gets these, also files and errors
  plug :put_safe_headers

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

  # answer requests that only want the headers
  plug Plug.Head
  # find the right page
  plug SlowrontoWeb.Router

  # only while developing, the refresh code runs in a frame inside our page and the rules below block that
  if code_reloading? do
    defp put_safe_headers(%{path_info: ["phoenix" | _]} = conn, _opts), do: conn
  end

  # tells the browser to only run and load our own files, so nobody can sneak in theirs
  defp put_safe_headers(conn, _opts) do
    # older iPhones need the address of the live connection spelled out
    live = String.replace_prefix(url(), "http", "ws")

    put_secure_browser_headers(conn, %{
      "content-security-policy" =>
        "default-src 'self'; connect-src 'self' #{live}; object-src 'none'; " <>
          "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    })
  end
end
