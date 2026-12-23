# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# supervisor.ex
# Starts the store and one process for each feed, and restarts any that crash

defmodule Slowronto.Feeds.Supervisor do
  # makes this a supervisor
  use Supervisor

  # shorter names for the modules we use
  alias Slowronto.Feeds
  alias Slowronto.Feeds.{Poller, Store}

  # starts it
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  # runs when it starts
  @impl true
  def init(opts) do
    # tests turn the feeds off and only use the store
    feeds = if Keyword.get(opts, :poll, true), do: Feeds.names(), else: []
    # the store goes first because the feeds need it
    children = [Store | Enum.map(feeds, &{Poller, &1})]
    # if one part crashes, restart only that part
    # the normal limit is 3 crashes in 5 seconds, which is too low if all the feeds crash together
    # each feed waits before asking again, so a higher limit does not bother the TTC
    Supervisor.init(children, strategy: :one_for_one, max_restarts: 20, max_seconds: 10)
  end
end
