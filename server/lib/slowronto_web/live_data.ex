# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# live_data.ex
# Builds the messages we send to browsers, kept small because most people are on phones

defmodule SlowrontoWeb.LiveData do
  # shorter names for the modules we use
  alias Slowronto.{Feeds, Subway}
  alias Slowronto.Subway.Delays

  # everything we know, for a browser that just joined
  def everything(now \\ System.os_time(:second)) do
    # put all the parts together
    now |> ages() |> Map.merge(alerts(now)) |> Map.merge(vehicles()) |> Map.merge(subway(now))
  end

  # only what changed when one feed has new data, the ages always come along
  def changed(feed, now \\ System.os_time(:second))
  # new alerts
  def changed(:subway_alerts, now), do: now |> ages() |> Map.merge(alerts(now))
  # new bus and streetcar positions
  def changed(:surface_vehicles, now), do: now |> ages() |> Map.merge(vehicles())
  # new arrivals, delays and line states
  def changed(:subway_now, now), do: now |> ages() |> Map.merge(subway(now))
  # browsers do not need the raw predictions, only how old they are
  def changed(_feed, now), do: ages(now)

  # how many seconds old each feed is, or nil if we never got it
  # we send ages and not times because the clock on a phone can be wrong
  defp ages(now) do
    # take only the age from each status
    ages = Map.new(Feeds.status(now), fn {feed, status} -> {feed, status.age_seconds} end)
    # also say when the browser should start calling it old
    %{ages: ages, old_after: Feeds.old_after()}
  end

  # the alerts that are active right now
  defp alerts(now) do
    %{
      alerts:
        for alert <- Feeds.active_alerts(now) do
          # the browser only needs these parts
          Map.take(alert, [:id, :effect, :text, :lines])
        end
    }
  end

  # the next trains at each platform, the normal gaps, the delays and how each line is doing
  defp subway(now) do
    # the newest answer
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
  defp vehicles do
    %{
      # the ones without a line are not on a trip
      vehicles:
        for %{line: line} = vehicle when line not in [nil, ""] <- latest(:surface_vehicles) do
          [
            vehicle.vehicle_id,
            round((vehicle.lat - 43) * 10_000),
            round((vehicle.lon + 80) * 10_000)
          ]
        end
    }
  end

  # the last good data from a feed, or an empty list if there is none
  defp latest(feed) do
    # ask the feeds
    case Feeds.latest(feed) do
      # we have some
      {:ok, data, _made_at} -> data
      # we never got any
      :none -> []
    end
  end
end
