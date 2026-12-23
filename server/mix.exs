# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# mix.exs
# Describes the project: its name, the packages it needs and its shortcut commands

defmodule Slowronto.MixProject do
  # makes this a mix project
  use Mix.Project

  # the main settings
  def project do
    [
      # the name of the app
      app: :slowronto,
      # our version
      version: "0.1.0",
      # the Elixir versions we work with
      elixir: "~> 1.17",
      # which folders to compile
      elixirc_paths: elixirc_paths(Mix.env()),
      # in production, stop everything if the app stops
      start_permanent: Mix.env() == :prod,
      # our shortcut commands
      aliases: aliases(),
      # the packages we need
      deps: deps(),
      # also run the template compiler
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      # reload code when files change
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # what to run when the app starts
  def application do
    [
      # start with this module
      mod: {Slowronto.Application, []},
      # also turn on logging and the runtime tools
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  # settings for running mix itself
  def cli do
    # run the precommit shortcut in test mode
    [preferred_envs: [precommit: :test]]
  end

  # tests also need the test helper files
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  # everything else only needs lib
  defp elixirc_paths(_), do: ["lib"]

  # the packages we use
  defp deps do
    [
      # the web framework
      {:phoenix, "~> 1.8.19"},
      # connects Phoenix and the database tools
      {:phoenix_ecto, "~> 4.5"},
      # talks to databases with SQL
      {:ecto_sql, "~> 3.13"},
      # lets Ecto use SQLite
      {:ecto_sqlite3, ">= 0.0.0"},
      # refreshes the browser when files change
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      # gives us the HTML templates, we do not use its live pages
      {:phoenix_live_view, "~> 1.2.0"},
      # turns our TypeScript and CSS into files for the browser
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      # reads and writes JSON
      {:jason, "~> 1.2"},
      # the web server
      {:bandit, "~> 1.5"},
      # downloads things from the web
      {:req, "~> 0.7.5"},
      # reads files inside a zip a little at a time
      {:unzip, "~> 0.13.0"},
      # reads csv files
      {:nimble_csv, "~> 1.3"},
      # reads the live feed format
      {:protobuf, "~> 0.17.1"},
      # knows about time zones and daylight saving
      {:tz, "~> 0.28.4"}
    ]
  end

  # shortcut commands
  defp aliases do
    [
      # gets everything ready the first time
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      # makes the database and its tables
      "ecto.setup": ["ecto.create", "ecto.migrate"],
      # deletes the database and makes it again
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      # gets the test database ready and runs the tests
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      # downloads esbuild if we do not have it
      "assets.setup": ["esbuild.install --if-missing"],
      # builds the browser files
      "assets.build": ["compile", "esbuild slowronto"],
      # runs the browser code tests
      "assets.test": ["cmd --cd assets node --test test/*.test.ts"],
      # checks the TypeScript types
      "assets.types": ["cmd --cd assets npx -y -p typescript@5 tsc"],
      # builds smaller browser files for production
      "assets.deploy": ["esbuild slowronto --minify", "phx.digest"],
      # checks everything before a commit
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --unused",
        "format",
        "assets.types",
        "assets.test",
        "test"
      ]
    ]
  end
end
