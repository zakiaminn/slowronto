# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# normals.ex
# Works out the normal ride time and gap between trains for each pair of neighbouring platforms

defmodule Slowronto.Schedule.Normals do
  # turns stop visits into rides between neighbours
  # visits look like {trip_id, order, stop_id, arrive}
  # trips is a map from trip id to {line, service}
  def rides(visits, trips) do
    # put each trip's stops together and in order
    visits
    |> Enum.sort()
    # look at every stop and the one after it
    |> Enum.chunk_every(2, 1, :discard)
    # keep only the ones that are part of the same trip
    |> Enum.flat_map(fn
      # both stops have the same trip id
      [{trip, _, from, leave}, {trip, _, to, arrive}] ->
        # look up the line and service
        {line, service} = Map.fetch!(trips, trip)
        # the live feed only has arrivals, so we measure from arrival to arrival here too
        [{service, {line, from, to}, leave, arrive - leave}]

      # the trip ended here
      _ ->
        []
    end)
  end

  # gives back one row for each pair and hour, for a day with these services
  def for_services(rides, services) do
    rides
    # keep only trains that run on this kind of day
    |> Enum.filter(fn {service, _, _, _} -> service in services end)
    # collect the trains for each pair of platforms
    |> Enum.group_by(
      fn {_, pair, _, _} -> pair end,
      fn {_, _, leave, ride} -> {leave, ride} end
    )
    # work out each pair by itself
    |> Enum.flat_map(fn {pair, trains} -> pair_rows(pair, Enum.sort(trains)) end)
  end

  # one train all day has no gap, so there is nothing to compare with
  defp pair_rows(_pair, [_only_one]), do: []

  # makes the rows for one pair of platforms
  defp pair_rows({line, from, to}, trains) do
    # the time each train is at the first platform
    times = Enum.map(trains, fn {leave, _ride} -> leave end)
    # the wait from each train to the next one
    gaps = Enum.zip_with(tl(times), times, fn next, this -> next - this end)
    # the last train has no next one, so use the gap before it
    gaps = gaps ++ [List.last(gaps)]

    # put each train beside its gap
    trains
    |> Enum.zip(gaps)
    # collect them by hour, 25 means 1 a.m. the next day
    |> Enum.group_by(fn {{leave, _ride}, _gap} -> div(leave, 3600) end)
    # make one row for each hour
    |> Enum.map(fn {hour, group} ->
      %{
        # the line
        line: line,
        # the first platform
        from_stop: from,
        # the next platform
        to_stop: to,
        # the hour of the service day
        hour: hour,
        # the middle ride time
        ride_seconds: median(for {{_leave, ride}, _gap} <- group, do: ride),
        # the middle gap
        gap_seconds: median(for {_train, gap} <- group, do: gap)
      }
    end)
  end

  # gives back one row for each platform with its first train, for a day with these services
  # visits and trips look the same as for rides
  def first_trains(visits, trips, services) do
    # every time a train is at a platform on this kind of day
    times =
      for {trip, _order, stop, arrive} <- visits,
          {line, service} = Map.fetch!(trips, trip),
          service in services,
          do: {{line, stop}, arrive}

    # keep the earliest one for each platform
    first =
      Enum.reduce(times, %{}, fn {key, time}, all ->
        Map.update(all, key, time, &min(&1, time))
      end)

    # make the rows
    for {{line, stop}, seconds} <- first, do: %{line: line, stop_id: stop, seconds: seconds}
  end

  # finds the middle value, one odd train cannot move it much
  def median(values) do
    # put them in order
    sorted = Enum.sort(values)
    # how many there are
    count = length(sorted)
    # the two values around the middle, they are the same one when the count is odd
    [low, high] = Enum.map([div(count - 1, 2), div(count, 2)], &Enum.at(sorted, &1))
    # meet in the middle
    (low + high) / 2
  end
end
