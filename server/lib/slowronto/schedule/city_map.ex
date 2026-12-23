# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# city_map.ex
# Turns platforms into stations and tracks that can be drawn on a map, and says where each platform's trains go

defmodule Slowronto.Schedule.CityMap do
  # gives back the station name for each platform, stops is every platform and station
  def station_names(stops) do
    # look up stops by their id
    by_id = Map.new(stops, &{&1.stop_id, &1})
    Map.new(stops, &{&1.stop_id, station_name(by_id, &1)})
  end

  # stops is every platform and station, pairs is a list of {line, from platform, to platform}
  def build(stops, pairs) do
    # look up stops by their id
    by_id = Map.new(stops, &{&1.stop_id, &1})
    # the platforms trains really use
    used = pairs |> Enum.flat_map(fn {_line, from, to} -> [from, to] end) |> Enum.uniq()
    # the station name for each platform
    names = stops |> station_names() |> Map.take(used)

    # one track for each pair of stations, trains in both directions share it
    tracks =
      for {line, from, to} <- pairs, names[from] != names[to], uniq: true do
        # put the names in order so both directions look the same
        [line | Enum.sort([names[from], names[to]])]
      end

    # one station for each name
    stations =
      used
      |> Enum.group_by(&names[&1])
      |> Enum.map(fn {name, platforms} -> station(name, Enum.map(platforms, &by_id[&1])) end)

    # where trains go next from each platform
    next = pairs |> Enum.sort() |> Map.new(fn {line, from, to} -> {{line, from}, to} end)

    # each platform trains leave from, with its station, its line and the last station on the way
    platforms =
      for {line, from} <- Map.keys(next) do
        [from, names[from], line, names[last_stop(next, line, from, MapSet.new())]]
      end

    # sort them so the answer is always the same
    %{
      stations: Enum.sort_by(stations, & &1.name),
      tracks: Enum.sort(tracks),
      platforms:
        Enum.sort_by(platforms, fn [id, name, line, toward] -> {name, line, toward, id} end)
    }
  end

  # follows the trains from one platform to the next until the line ends
  defp last_stop(next, line, here, seen) do
    # the platform after this one
    there = next[{line, here}]
    # stop at the end, or when we go in a circle
    if there == nil or there in seen,
      do: here,
      else: last_stop(next, line, there, MapSet.put(seen, here))
  end

  # some platforms are missing their station, so we go by name and not by id
  defp station_name(by_id, platform) do
    # its station if it has one, or the platform itself
    stop = by_id[platform.parent_id] || platform
    # "Spadina Station - Northbound Platform" becomes "Spadina"
    stop.name |> String.split(" Station") |> hd()
  end

  # puts a station in the middle of its platforms
  defp station(name, platforms) do
    # five decimals is about 1 metre
    %{name: name, lat: middle(platforms, :lat), lon: middle(platforms, :lon)}
  end

  # the average of one number over all the platforms
  defp middle(platforms, field) do
    # add them up and divide
    Float.round(Enum.sum(Enum.map(platforms, &Map.fetch!(&1, field))) / length(platforms), 5)
  end
end
