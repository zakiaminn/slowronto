# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# feeds.ex
# Answers questions about the live feeds, the rest of the server only talks to this file

defmodule Slowronto.Feeds do
  # a shorter name for the place that keeps the answers
  alias Slowronto.Feeds.Store

  # every feed, what is in it, and if an empty answer can be true
  # no alerts is good news, but no trains usually means the feed had a hiccup
  @feeds %{
    subway_trips: %{
      url: "https://gtfsrt.ttc.ca/trips/subway?format=binary",
      kind: :trips,
      empty_ok: false
    },
    subway_alerts: %{
      url: "https://gtfsrt.ttc.ca/alerts/subway?format=binary",
      kind: :alerts,
      empty_ok: true
    },
    surface_vehicles: %{
      url: "https://bustime.ttc.ca/gtfsrt/vehicles",
      kind: :vehicles,
      empty_ok: false
    },
    surface_trips: %{
      url: "https://bustime.ttc.ca/gtfsrt/trips",
      kind: :trips,
      empty_ok: false
    }
  }

  # data older than this many seconds is called old, that is about four missed downloads
  @old_after 120
  # the PubSub topic for news about feeds
  @topic "feeds"

  # the names of all the feeds
  def names, do: Map.keys(@feeds)

  # the settings for one feed
  def settings(feed), do: Map.fetch!(@feeds, feed)

  # how many seconds until data is called old
  def old_after, do: @old_after

  # asks to get a {:feed_updated, feed} message each time a feed has new data
  def subscribe, do: Phoenix.PubSub.subscribe(Slowronto.PubSub, @topic)

  # tells everyone who asked that a feed has new data
  def announce(feed),
    do: Phoenix.PubSub.broadcast(Slowronto.PubSub, @topic, {:feed_updated, feed})

  # gives back the last good data and when it was made, or :none
  def latest(feed), do: Store.data(feed)

  # says how every feed is doing, for the notes on the screen
  def status(now \\ System.os_time(:second)) do
    # work out each feed by itself
    Map.new(names(), fn feed ->
      # when its last good data was made
      made_at = Store.made_at(feed)
      # how old that is, and never less than zero if the clocks disagree
      age = made_at && max(0, now - made_at)
      # put it together
      {feed, %{state: state(age), age_seconds: age, problem: Store.problem(feed)}}
    end)
  end

  # the alerts that are active right now
  def active_alerts(now) do
    # ask for the last good ones
    case latest(:subway_alerts) do
      # keep the active ones
      {:ok, alerts, _made_at} -> Enum.filter(alerts, &active?(&1.periods, now))
      # we never got any
      :none -> []
    end
  end

  # an alert with no times is always active
  defp active?([], _now), do: true

  # check if now is inside any of its times
  defp active?(periods, now) do
    Enum.any?(periods, fn {first, last} ->
      # a missing or zero time means there is no limit on that side
      (first in [nil, 0] or first <= now) and (last in [nil, 0] or now <= last)
    end)
  end

  # we never got any data
  defp state(nil), do: :no_data
  # it is too old to call live
  defp state(age) when age > @old_after, do: :old
  # it is fine
  defp state(_age), do: :live
end
