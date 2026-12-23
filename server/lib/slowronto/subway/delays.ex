# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# delays.ex
# Finds the slow parts of each line and the parts with no trains, and gives each one a slowness from 1 to 5

defmodule Slowronto.Subway.Delays do
  # the smallest delay worth showing in seconds
  # Line 1 trains were up to 9 minutes over the schedule all morning on a day with no Line 1 alert
  @smallest 600
  # nothing is slower than this, and a part with no trains is always this slow
  @slowest 5

  # the same in minutes, so the words on the site always match it
  def smallest_minutes, do: div(@smallest, 60)

  # finds every slow part and every part with no service
  # directions and trips come from trips.ex, alerts are the ones that are active now
  # names has the station of each platform
  def find(directions, trips, alerts, names \\ %{}) do
    # the parts with no trains, they go first because nobody can ride there
    closed = Enum.flat_map(directions, &closed(&1, alerts, names))

    trips
    # keep the trips that lost enough time
    |> Enum.filter(&(&1.long? and &1.extra != nil and &1.extra >= @smallest))
    # start with the worst one, and skip trips over a part we already have
    |> Enum.sort_by(& &1.extra, :desc)
    |> Enum.reduce(closed, fn trip, found ->
      if Enum.any?(found, &overlap?(&1, trip)), do: found, else: [slow(trip) | found]
    end)
    |> Enum.reverse()
  end

  # how slow each line is as a whole, from 1 to 5, the worse direction counts
  def line_slowness(directions, delays) do
    directions
    |> Enum.group_by(& &1.line, fn direction ->
      # the normal time from one end to the other
      normal = elem(direction.clock, direction.last)
      slowness(normal + lost(direction, delays), normal)
    end)
    |> Map.new(fn {line, both} -> {line, Enum.max(both)} end)
  end

  # all the seconds you lose on the way in one direction
  defp lost(direction, delays) do
    delays
    |> Enum.filter(&(&1.direction == direction))
    |> Enum.sort_by(& &1.from)
    # put the parts that touch together
    |> Enum.chunk_while([], &touching/2, &{:cont, &1, []})
    # those are mostly one problem and the trains waiting behind it, so only the worst one counts
    |> Enum.map(fn parts -> parts |> Enum.map(& &1.extra) |> Enum.max(fn -> 0 end) end)
    |> Enum.sum()
  end

  # puts a part with the one before it if it starts where that one ends, or starts a new group
  defp touching(part, [last | _] = group) when part.from <= last.to, do: {:cont, [part | group]}
  defp touching(part, []), do: {:cont, [part]}
  defp touching(part, group), do: {:cont, group, [part]}

  # one slow part
  defp slow(%{normal: normal, extra: extra} = trip) do
    trip
    |> Map.take([:direction, :from, :to, :extra])
    |> Map.merge(%{kind: :slow, slowness: slowness(normal + extra, normal)})
  end

  # the parts of one direction that an alert says have no trains
  defp closed(direction, alerts, names) do
    alerts
    |> Enum.filter(&(&1.effect == :no_service and direction.line in &1.lines))
    |> Enum.flat_map(&named(direction, &1.stops, names))
    |> Enum.uniq()
    |> Enum.sort()
    # cut the list where a station is missing
    |> Enum.chunk_while([], &chunk/2, &{:cont, &1, []})
    # one station alone is only a closed station, trains still go past it
    |> Enum.filter(&match?([_, _ | _], &1))
    |> Enum.map(fn [to | _] = places ->
      from = List.last(places)
      # the time this part takes at the slowest speed
      normal = elem(direction.clock, to) - elem(direction.clock, from)

      %{
        kind: :no_service,
        direction: direction,
        from: from,
        to: to,
        slowness: @slowest,
        extra: normal * (@slowest - 1)
      }
    end)
  end

  # an alert that names no platforms is about the whole line
  defp named(direction, [], _names), do: Map.values(direction.places)

  # the places in this direction that an alert is about
  defp named(direction, stops, names) do
    places = for {platform, place} <- direction.places, platform in stops, do: place

    if length(places) > 1 do
      # the TTC forgets some platforms, so the other platform of the same station counts too
      stations = MapSet.new(stops, &Map.get(names, &1, &1))

      for {platform, place} <- direction.places,
          Map.get(names, platform, platform) in stations,
          do: place
    else
      # none, or only one that both ways can share, so it is not about this way
      places
    end
  end

  # puts a place with the ones right before it, or starts a new group
  defp chunk(place, [last | _] = group) when place == last + 1, do: {:cont, [place | group]}
  defp chunk(place, []), do: {:cont, [place]}
  defp chunk(place, group), do: {:cont, group, [place]}

  # true if two parts share some track, trips count as parts too
  def overlap?(a, b), do: a.direction == b.direction and a.from < b.to and b.from < a.to

  # live time compared to normal time, kept between 1 and 5
  defp slowness(live, normal), do: (live / normal) |> max(1) |> min(@slowest)
end
