# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# prod.exs
# Settings for the real site that are fixed when it is built

# lets us use the config command
import Config

# the list of built browser files, made by mix assets.deploy
config :slowronto, SlowrontoWeb.Endpoint, cache_static_manifest: "priv/static/cache_manifest.json"

# send everyone to the https version of the site
config :slowronto, SlowrontoWeb.Endpoint,
  force_ssl: [
    # trust the tunnel when it says the visitor used https
    rewrite_on: [:x_forwarded_proto],
    # do not force https on the server itself
    exclude: [hosts: ["localhost", "127.0.0.1"]]
  ]

# leave debug messages out of the logs
config :logger, level: :info
