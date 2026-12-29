# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# board.ex
# Puts the next trains, the delays and how each line is doing in one small answer, without touching anything live

defmodule Slowronto.Subway.Board do
  # a shorter name for the module that finds the delays
  alias Slowronto.Subway.Delays

  # a train this many seconds late may still be at the platform
  @just_left 30
  # predictions are whole minutes, so two trains closer than this are the same minute
  @same_minute 60
  # how many trains to show for each platform
  @trains 3

  # what we have before anything is known
  def empty do
    %{
      arrivals: %{},
      gaps: %{},
      lines: %{},
      delays: [],
      slowness: %{},
      trips: %{},
      schedule: nil,
      guessing: false
    }
  end

  # puts it all together, info has these parts:
  # trips and alerts from the feeds, trips_live? is false when the trips are too old
  # lines is every line in the schedule, times is what is normal this hour
  # names has the station for each platform, schedule is the number of the schedule all of that came from
  # out_of_date is true when that schedule has ended
  # measured comes from trips.ex, delays and slowness come from delays.ex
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
      lines: Map.new(info.lines, &{&1, state(&1, trips, info, now)}),
      # the slow parts and the parts with no trains, the most important one first
      delays: delays(info),
      # how slow each line is as a whole, from 1 to 5
      slowness: Map.new(info.slowness, fn {line, slowness} -> {line, short(slowness)} end),
      # how long a short trip from each platform takes
      trips: Map.new(info.measured, &trip(&1, info)),
      # browsers get a new map when this number changes
      schedule: info.schedule,
      # true when what is normal is only a guess
      guessing: info.out_of_date
    }
  end

  # every delay with station names, ready for the map and the words
  defp delays(info) do
    info.delays
    # no trains is worse than slow, and more lost time is worse than less
    |> Enum.sort_by(&{&1.kind == :slow, -&1.extra})
    |> Enum.map(fn delay ->
      %{
        kind: delay.kind,
        line: delay.direction.line,
        from: name(delay, :from, info.names),
        to: name(delay, :to, info.names),
        slowness: short(delay.slowness),
        # nobody knows how long a ride takes when there are no trains
        minutes: if(delay.kind == :slow, do: round(delay.extra / 60))
      }
    end)
    # the same part in both directions is said once, for the worse one
    |> Enum.uniq_by(&{&1.line, &1.kind, Enum.sort([&1.from, &1.to])})
  end

  # a short trip as {platform, [where it goes, normal seconds, seconds right now or nil]}
  # a list is smaller than a map, and there is one for each platform
  defp trip(trip, %{names: names, delays: delays}) do
    # nobody can take this trip when there are no trains on a part of it
    stopped? = Enum.any?(delays, &(&1.kind == :no_service and Delays.overlap?(&1, trip)))
    now = if trip.extra && not stopped?, do: round(trip.normal + trip.extra)
    {elem(trip.direction.platforms, trip.from), [name(trip, :to, names), round(trip.normal), now]}
  end

  # the station at one end of a delay or a trip
  defp name(part, side, names), do: names[elem(part.direction.platforms, Map.fetch!(part, side))]

  # two decimals are enough for drawing
  defp short(number), do: Float.round(number / 1, 2)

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

  # these never get mixed up
  defp state(line, trips, info, now) do
    # true if any train on this line is still coming
    trains? =
      Enum.any?(trips, &(&1.line == line and Enum.any?(&1.stops, fn s -> coming?(s, now) end)))

    # true if the schedule has trains this hour
    planned? = Enum.any?(info.times, fn {{of_line, _, _}, _} -> of_line == line end)
    # true if part of it is not running
    stopped? = stopped?(line, info)

    cond do
      # no trains planned and none coming, it is just closed
      not planned? and not trains? -> :closed
      # an alert says there is no service
      stopped? -> :no_service
      # there should be trains but we cannot see any
      not trains? -> :no_data
      # trains are coming and part of the line is slow
      Enum.any?(info.delays, &(&1.direction.line == line)) -> :slow
      # trains are coming and we know that they are fine
      measured?(line, info.measured) -> :normal
      # trains are coming but we did not see enough of them yet
      true -> :running
    end
  end

  # true if an alert says that a part of this line has no trains
  defp stopped?(line, info) do
    # delays.ex already found the parts, and it leaves out one closed station that trains still go past
    Enum.any?(info.delays, &(&1.kind == :no_service and &1.direction.line == line)) or
      Enum.any?(info.alerts, fn alert ->
        alert.effect == :no_service and line in alert.lines and not placed?(alert, line, info)
      end)
  end

  # true if delays.ex could find out where on this line the alert is
  # when it could not, we have to believe that it is about a part of the line
  defp placed?(alert, line, info) do
    # a line is only in here when its delays were looked for
    Map.has_key?(info.slowness, line) and
      Enum.any?(alert.stops, &Map.has_key?(info.names, &1))
  end

  # true if we could measure at least half of the trips that can show a delay
  defp measured?(line, measured) do
    trips = Enum.filter(measured, &(&1.direction.line == line and &1.long?))
    trips != [] and Enum.count(trips, & &1.extra) * 2 >= length(trips)
  end
end
