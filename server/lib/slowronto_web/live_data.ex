# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# live_data.ex
# Builds the messages we send to browsers, kept small because most people are on phones

defmodule SlowrontoWeb.LiveData do
  # shorter names for the modules we use
  alias Slowronto.{Feeds, Subway}
  alias Slowronto.Feeds.Store
  alias Slowronto.Subway.Delays

  # everything we know, for a browser that just joined
  def everything(now \\ System.os_time(:second)) do
    # put all the parts together
    for feed <- [:subway_alerts, :surface_vehicles, :subway_now], reduce: ages(now) do
      message -> Map.merge(message, part(feed, now))
    end
  end

  # only what changed when one feed has new data, the ages always come along
  def changed(feed, now \\ System.os_time(:second)), do: Map.merge(ages(now), part(feed, now))

  # turns the big parts into text when they change and keeps it, LiveUpdates calls this
  # every browser gets the same text, so a thousand of them do not need a thousand copies
  def prepare(feed, now \\ System.os_time(:second))

  def prepare(feed, now) when feed in [:surface_vehicles, :subway_now] do
    # only if we have it
    with {:ok, data, _made_at} <- Feeds.latest(feed) do
      # the text is kept next to the feeds, so it is still there when a process crashes
      Store.put_data({:text, feed}, Jason.encode!(for_browsers(feed, data, now)), now)
    end
  end

  # the other parts are small
  def prepare(_feed, _now), do: :ok

  # the alerts that are active right now
  defp part(:subway_alerts, now) do
    # the browser only needs these parts
    alerts = for alert <- Feeds.active_alerts(now), do: Map.take(alert, ~w(id effect text lines)a)
    %{alerts: alerts}
  end

  # where the buses and streetcars are, or nothing if we do not know yet
  defp part(:surface_vehicles, _now) do
    case Store.data({:text, :surface_vehicles}) do
      {:ok, text, _made_at} -> %{vehicles: Jason.Fragment.new(text)}
      :none -> %{}
    end
  end

  # everything about the subway, and how many seconds ago we worked it out
  defp part(:subway_now, now) do
    case Store.data({:text, :subway_now}) do
      {:ok, text, made_at} -> %{subway: Jason.Fragment.new(text), subway_age: now - made_at}
      :none -> %{}
    end
  end

  # browsers do not need the raw predictions, only how old they are
  defp part(_feed, _now), do: %{}

  # how many seconds old each feed is, or nil if we never got it
  # we send ages and not times because the clock on a phone can be wrong
  defp ages(now) do
    # take only the age from each status
    ages = Map.new(Feeds.status(now), fn {feed, status} -> {feed, status.age_seconds} end)
    # also say when the browser should start calling it old
    %{ages: ages, old_after: Feeds.old_after()}
  end

  # the next trains at each platform, the normal gaps, the delays and how each line is doing
  defp for_browsers(:subway_now, _board, now) do
    # the newest answer, or an empty one when it is too old
    board = Subway.latest(now)
    # send seconds from now and not times, because the clock on a phone can be wrong
    arrivals = Map.new(board.arrivals, fn {id, times} -> {id, Enum.map(times, &(&1 - now))} end)
    # the words also need to know which delays are too small to be in there
    Map.merge(board, %{arrivals: arrivals, smallest_delay: Delays.smallest_minutes()})
  end

  # where each bus and streetcar is, as short lists like ["4401", 6512, 6077]
  # the first one is the vehicle, so the browser can move it from its old place
  # the others are how far it is north of 43 degrees and east of -80 degrees, in steps of 0.0001 degrees
  # a step is about 10 metres, which is plenty for a city map, and small numbers save 10 KB in rush hour
  defp for_browsers(:surface_vehicles, vehicles, _now) do
    # the ones without a line are not on a trip
    for %{line: line} = vehicle when line not in [nil, ""] <- vehicles do
      [
        vehicle.vehicle_id,
        round((vehicle.lat - 43) * 10_000),
        round((vehicle.lon + 80) * 10_000)
      ]
    end
  end
end
