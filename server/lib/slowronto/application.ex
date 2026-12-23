# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# application.ex
# Starts every part of the server and restarts any part that crashes

defmodule Slowronto.Application do
  # leave this module out of the generated docs
  @moduledoc false

  # makes this the module that starts the app
  use Application

  # runs when the app starts
  @impl true
  def start(_type, _args) do
    # the parts to start, in this order
    children = [
      # the database
      Slowronto.Repo,
      # brings the database tables up to date
      {Ecto.Migrator,
       repos: Application.fetch_env!(:slowronto, :ecto_repos), skip: skip_migrations?()},
      # passes messages between parts of the server
      {Phoenix.PubSub, name: Slowronto.PubSub},
      # runs one-time jobs, a job that crashes does not hurt anything else
      {Task.Supervisor, name: Slowronto.TaskSupervisor},
      # one process for each live feed
      {Slowronto.Feeds.Supervisor, poll: Application.fetch_env!(:slowronto, :poll_feeds)},
      # looks for a new schedule every day
      {Slowronto.Schedule.Updater, enabled: Application.fetch_env!(:slowronto, :update_schedule)},
      # keeps the next trains and line states ready
      {Slowronto.Subway, enabled: Application.fetch_env!(:slowronto, :watch_subway)},
      # the web server, it needs everything above to be ready
      SlowrontoWeb.Endpoint,
      # sends new data to every open browser, so it needs the web server first
      SlowrontoWeb.LiveUpdates
    ]

    # if one part crashes, restart only that part
    # the normal limit is 3 crashes in 5 seconds and then everything stops, that is too strict for us
    opts = [
      strategy: :one_for_one,
      max_restarts: 20,
      max_seconds: 10,
      name: Slowronto.Supervisor
    ]

    # start them all
    Supervisor.start_link(children, opts)
  end

  # runs when the settings change while the app is on
  @impl true
  def config_change(changed, _new, removed) do
    # pass the new settings to the web server
    SlowrontoWeb.Endpoint.config_change(changed, removed)
    # say it worked
    :ok
  end

  # only a built release updates the tables by itself
  defp skip_migrations?() do
    # RELEASE_NAME is only set inside a release
    System.get_env("RELEASE_NAME") == nil
  end
end
