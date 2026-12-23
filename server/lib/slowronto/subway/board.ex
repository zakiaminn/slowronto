# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# board.ex
# Works out the next trains, the normal gaps and how each line is doing, without touching anything live

defmodule Slowronto.Subway.Board do
  # a train this many seconds late may still be at the platform
  @just_left 30
  # predictions are whole minutes, so two trains closer than this are the same minute
  @same_minute 60
  # how many trains to show for each platform
  @trains 3

  # what we have before anything is known
  def empty, do: %{arrivals: %{}, gaps: %{}, lines: %{}}

  # puts it all together, info has these parts:
  # trips and alerts from the feeds, trips_live? is false when the trips are too old
  # lines is every line in the schedule, times is what is normal this hour
  def build(info, now) do
    # old predictions are worse than none
    trips = if info.trips_live?, do: info.trips, else: []

    %{
      # the next trains at each platform
      arrivals: arrivals(trips, now),
      # the normal seconds between trains at each platform
      gaps:
        Map.new(info.times, fn {{_line, from, _to}, normal} ->
          {from, round(normal.gap_seconds)}
        end),
      # one word for how each line is doing
      lines: Map.new(info.lines, &{&1, state(&1, trips, info, now)})
    }
  end

  # a map from platform to the times of its next trains
  defp arrivals(trips, now) do
    # every stop of every train that has not left yet
    stops = for trip <- trips, stop <- trip.stops, coming?(stop, now), do: stop

    # put the ones for the same platform together
    stops
    |> Enum.group_by(& &1.stop_id, & &1.time)
    |> Map.new(fn {platform, times} -> {platform, next_trains(times)} end)
  end

  # true if the train is not gone yet
  defp coming?(stop, now), do: stop.time >= now - @just_left

  # the first few trains in order, with only one for each minute
  defp next_trains(times) do
    times
    |> Enum.sort()
    # keep a train only if it is far enough behind the last one we kept
    |> Enum.reduce([], fn
      time, [last | _] = kept when time - last < @same_minute -> kept
      time, kept -> [time | kept]
    end)
    # we built it backwards
    |> Enum.reverse()
    |> Enum.take(@trains)
  end

  # these four never get mixed up, being slow will be added when we can measure it
  defp state(line, trips, info, now) do
    # true if any train on this line is still coming
    trains? =
      Enum.any?(trips, &(&1.line == line and Enum.any?(&1.stops, fn s -> coming?(s, now) end)))

    # true if the schedule has trains this hour
    planned? = Enum.any?(info.times, fn {{of_line, _, _}, _} -> of_line == line end)
    # true if an alert says part of it is not running
    stopped? = Enum.any?(info.alerts, &(&1.effect == :no_service and line in &1.lines))

    cond do
      # no trains planned and none coming, it is just closed
      not planned? and not trains? -> :closed
      # an alert says there is no service
      stopped? -> :no_service
      # trains are coming
      trains? -> :running
      # there should be trains but we cannot see any
      true -> :no_data
    end
  end
end
