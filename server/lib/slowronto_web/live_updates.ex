# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# live_updates.ex
# Listens for new feed data and sends it to every open browser
# each message is made once and shared, so many visitors cost about the same as one

defmodule SlowrontoWeb.LiveUpdates do
  # makes this a long running process
  use GenServer

  # shorter names for the modules we use
  alias Slowronto.Feeds
  alias SlowrontoWeb.{Endpoint, LiveData}

  # starts the process
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  # runs when the process starts
  @impl true
  def init(_) do
    # ask to hear about new feed data
    Feeds.subscribe()
    # get the parts ready that came in before we were listening
    for feed <- [:surface_vehicles, :subway_now], do: LiveData.prepare(feed)
    # there is nothing to remember
    {:ok, nil}
  end

  # a feed has new data
  @impl true
  def handle_info({:feed_updated, feed}, state) do
    # make the text for browsers that join later too
    LiveData.prepare(feed)
    # send the change to everyone on the live topic
    Endpoint.broadcast("live", "update", LiveData.changed(feed))
    # keep listening
    {:noreply, state}
  end
end
