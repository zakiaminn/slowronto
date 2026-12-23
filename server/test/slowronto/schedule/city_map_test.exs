# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# city_map_test.exs
# Checks that platforms become the right stations and tracks

defmodule Slowronto.Schedule.CityMapTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # a shorter name for the module we test
  alias Slowronto.Schedule.CityMap

  # makes one platform or station
  defp stop(id, name, lat, parent \\ nil),
    do: %{stop_id: id, name: name, lat: lat, lon: -79.4, parent_id: parent}

  test "platforms with and without a station become one station" do
    # the real data has this problem at Spadina and Kennedy
    stops = [
      stop("S", "Spadina", 43.0),
      stop("s1", "Spadina Station - Eastbound Platform", 43.10, "S"),
      stop("s2", "Spadina Station - Northbound Platform", 43.20),
      stop("G", "St George", 43.0),
      stop("g1", "St George Station - Eastbound Platform", 43.3, "G"),
      stop("g2", "St George Station - Northbound Platform", 43.3, "G")
    ]

    # two lines run between them
    map = CityMap.build(stops, [{"2", "s1", "g1"}, {"1", "g2", "s2"}])

    # two stations, each in the middle of its platforms
    assert [%{name: "Spadina", lat: 43.15}, %{name: "St George", lat: 43.3}] = map.stations
    # one track for each line
    assert map.tracks == [["1", "Spadina", "St George"], ["2", "Spadina", "St George"]]
  end

  test "both directions share one track" do
    # one platform for each direction
    stops = [
      stop("a1", "King Station - Northbound Platform", 43.1),
      stop("a2", "King Station - Southbound Platform", 43.1),
      stop("b1", "Union Station - Northbound Platform", 43.0),
      stop("b2", "Union Station - Southbound Platform", 43.0)
    ]

    # one track, not two
    assert %{tracks: [["1", "King", "Union"]]} =
             CityMap.build(stops, [{"1", "b1", "a1"}, {"1", "a2", "b2"}])
  end
end
