# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# runtime.exs
# Settings read each time the app starts, like ports and secrets

# lets us use the config command
import Config

# a built release only serves the site when PHX_SERVER is set
if System.get_env("PHX_SERVER") do
  # turn the web server on
  config :slowronto, SlowrontoWeb.Endpoint, server: true
end

# tests keep the port from test.exs
if config_env() != :test do
  # use the PORT setting, or 4000 if there is none
  config :slowronto, SlowrontoWeb.Endpoint,
    http: [port: String.to_integer(System.get_env("PORT", "4000"))]
end

# only while developing
if config_env() == :dev do
  # refresh the browser when these files change
  config :slowronto, SlowrontoWeb.Endpoint,
    live_reload: [
      patterns: [
        # built browser files
        ~r"priv/static/.*\.(js|css|png|svg)$"E,
        # the list of pages
        ~r"lib/slowronto_web/router\.ex$"E,
        # pages and layouts
        ~r"lib/slowronto_web/(controllers|components)/.*\.(ex|heex)$"E
      ]
    ]
end

# only on the real site
if config_env() == :prod do
  # where the database file is, stop if it was not given
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise "DATABASE_PATH is missing, for example /data/slowronto.db"

  # the secret used to sign data, stop if it was not given
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise "SECRET_KEY_BASE is missing, make one with: mix phx.gen.secret"

  # the web address of the site, stop if it was not given
  host =
    System.get_env("PHX_HOST") ||
      raise "PHX_HOST is missing, it is the web address of the site"

  # the real database
  config :slowronto, Slowronto.Repo,
    # the file to use
    database: database_path,
    # how many connections to keep open
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "5"))

  # the real web server
  config :slowronto, SlowrontoWeb.Endpoint,
    # links use the public https address
    url: [host: host, port: 443, scheme: "https"],
    # listen on every network address, IPv4 and IPv6
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}],
    # the secret from above
    secret_key_base: secret_key_base
end
