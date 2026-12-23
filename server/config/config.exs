# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# config.exs
# Settings shared by development, tests and production

# lets us use the config command
import Config

# tell the app which database module it has
config :slowronto, ecto_repos: [Slowronto.Repo]

# settings for the web server
config :slowronto, SlowrontoWeb.Endpoint,
  # the address used when making links
  url: [host: "localhost"],
  # use Bandit as the web server
  adapter: Bandit.PhoenixAdapter,
  # the biggest live message a browser may send in many small pieces
  # endpoint.ex has the same limit for messages in one piece
  http: [websocket_options: [max_fragmented_message_size: 1000]],
  # which modules make the error pages
  render_errors: [
    # one for web pages and one for JSON
    formats: [html: SlowrontoWeb.ErrorHTML, json: SlowrontoWeb.ErrorJSON],
    # do not wrap errors in the normal page
    layout: false
  ],
  # the message system that will push updates to browsers
  pubsub_server: Slowronto.PubSub

# settings for building the browser files
config :esbuild,
  # the esbuild version to use
  version: "0.25.4",
  # the build for our app
  slowronto: [
    # bundle the TypeScript and CSS into the static folder
    args: ~w(js/app.ts css/app.css --bundle --target=es2022 --outdir=../priv/static/assets),
    # run it from the assets folder
    cd: Path.expand("../assets", __DIR__),
    # lets TypeScript import from our Elixir packages
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# how each log line looks
config :logger, :default_formatter,
  # time, extra details, level and then the message
  format: "$time $metadata[$level] $message\n",
  # include the id of the web request
  metadata: [:request_id]

# use the tz package for time zones like America/Toronto
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# look for new schedules while the server runs
config :slowronto, :update_schedule, true

# ask the TTC for live data while the server runs
config :slowronto, :poll_feeds, true

# work out the next trains and line states while the server runs
config :slowronto, :watch_subway, true

# use Jason to read and write JSON
config :phoenix, :json_library, Jason

# load the settings for dev, test or prod, this has to stay last
import_config "#{config_env()}.exs"
