# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# history.ex
# Remembers the last few minutes of trains, so one odd prediction cannot move the map

defmodule Slowronto.Subway.History do
  # shorter names for the modules we use
  alias Slowronto.Subway.{Tracker, Trips}

  # what we know before the first download
  def new, do: %{tracker: Tracker.new(), looks: []}

  # we already added this download, so it must not count twice
  def add(%{tracker: %{looked_at: made_at}} = history, _directions, _trips, made_at), do: history

  # adds a new download, directions come from Trips.directions and trips from the feed
  def add(history, directions, trips, made_at) do
    # follow the trains
    tracker = Tracker.look(history.tracker, trips, made_at)
    # measure every trip once
    look = Trips.look(directions, tracker.trains, made_at)
    # keep it with the other ones from the last few minutes
    %{tracker: tracker, looks: Trips.recent([{made_at, look} | history.looks], made_at)}
  end

  # the answer for every trip right now, made from all the looks we kept
  def trips(history, directions), do: Trips.settle(directions, history.looks)
end
