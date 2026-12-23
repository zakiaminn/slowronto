# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# dev.exs
# Settings for working on the site on your own computer

# lets us use the config command
import Config

# the development database
config :slowronto, Slowronto.Repo,
  # keep the file in the server folder
  database: Path.expand("../slowronto_dev.db", __DIR__),
  # how many connections to keep open
  pool_size: 5,
  # show where a query came from in errors
  stacktrace: true,
  # show full details when a connection fails
  show_sensitive_data_on_connection_error: true

# the development web server
config :slowronto, SlowrontoWeb.Endpoint,
  # only this computer can open the site
  http: [ip: {127, 0, 0, 1}],
  # allow live connections from any address while testing
  check_origin: false,
  # reload Elixir code when it changes
  code_reloader: true,
  # show detailed error pages
  debug_errors: true,
  # signs data, this one is only for development
  secret_key_base: "azVZAzBC9iAoXD1eovlVZPBCwnvsCcY0LRmrtrCzvEkfJb7OSTpy5iBgOeMSaNPH",
  # programs to run beside the server
  watchers: [
    # rebuild the browser files when they change
    esbuild: {Esbuild, :install_and_run, [:slowronto, ~w(--sourcemap=inline --watch)]}
  ]

# keep development logs short
config :logger, :default_formatter, format: "[$level] $message\n"

# show more lines when something crashes
config :phoenix, :stacktrace_depth, 20

# set up web steps when they run so compiling is faster
config :phoenix, :plug_init_mode, :runtime
