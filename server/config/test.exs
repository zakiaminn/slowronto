# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# test.exs
# Settings for running the tests

# lets us use the config command
import Config

# the test database
config :slowronto, Slowronto.Repo,
  # keep it apart from the development one
  database: Path.expand("../slowronto_test.db", __DIR__),
  # how many connections to keep open
  pool_size: 5,
  # undo database changes after every test
  pool: Ecto.Adapters.SQL.Sandbox

# the web server settings for tests
config :slowronto, SlowrontoWeb.Endpoint,
  # a different port so tests never clash with development
  http: [ip: {127, 0, 0, 1}, port: 4002],
  # signs data, this one is only for tests
  secret_key_base: "LIe92XuE3Iy4fl6l4Kz0uxxKLRAGb2QcWMAkKeXvQKUzDxtW76ZQLDczdP83pwiz",
  # tests do not need a real server running
  server: false

# tests never go looking for new schedules by themselves
config :slowronto, :update_schedule, false

# tests never ask the TTC for live data
config :slowronto, :poll_feeds, false

# tests start the subway process themselves when they need it
config :slowronto, :watch_subway, false

# tests get made-up answers instead of using the web
config :slowronto, :http,
  # send every request to the test's own answers
  plug: {Req.Test, Slowronto.Http},
  # do not try again when an answer is an error
  retry: false

# only show warnings and errors
config :logger, level: :warning

# set up web steps when they run so compiling is faster
config :phoenix, :plug_init_mode, :runtime
