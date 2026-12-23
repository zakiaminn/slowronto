# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# normals_test.exs
# Checks the sums for normal rides and gaps

defmodule Slowronto.Schedule.NormalsTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # a shorter name for the module we test
  alias Slowronto.Schedule.Normals

  test "only joins stops from the same trip, in stop order" do
    # two trips with their stops mixed up
    visits = [{"t2", 1, "A", 500}, {"t1", 2, "B", 160}, {"t1", 1, "A", 100}, {"t1", 3, "C", 250}]
    # both are on line 1
    trips = %{"t1" => {"1", "wk"}, "t2" => {"1", "wk"}}

    # A to B takes 60 seconds and B to C takes 90
    assert Enum.sort(Normals.rides(visits, trips)) == [
             {"wk", {"1", "A", "B"}, 100, 60},
             {"wk", {"1", "B", "C"}, 160, 90}
           ]
  end

  test "uses the middle ride and gap for each hour" do
    # the pair of platforms
    pair = {"1", "A", "B"}
    # three trains at 8 a.m. and two at 9 a.m.
    rides =
      for {leave, ride} <- [
            {28_800, 60},
            {29_100, 70},
            {29_700, 200},
            {32_400, 90},
            {33_000, 110}
          ],
          do: {"wk", pair, leave, ride}

    # one row for each hour
    [eight, nine] = rides |> Normals.for_services(["wk"]) |> Enum.sort_by(& &1.hour)

    # gaps are 300, 600 and then 2700 to the first 9 a.m. train
    assert %{hour: 8, ride_seconds: 70.0, gap_seconds: 600.0} = eight
    # the last train uses the gap before it
    assert %{hour: 9, ride_seconds: 100.0, gap_seconds: 600.0} = nine
  end

  test "leaves out trains from other services" do
    # the same platforms on two kinds of day
    rides = [
      {"wk", {"1", "A", "B"}, 28_800, 60},
      {"wk", {"1", "A", "B"}, 29_100, 60},
      {"sat", {"1", "A", "B"}, 28_900, 500}
    ]

    # the Saturday train must not change the weekday numbers
    assert [%{ride_seconds: 60.0, gap_seconds: 300.0}] = Normals.for_services(rides, ["wk"])
  end

  test "keeps hours past midnight on the same service day" do
    # two trains after 1 a.m.
    rides = for leave <- [90_000, 90_600], do: {"wk", {"1", "A", "B"}, leave, 60}
    # they are in hour 25
    assert [%{hour: 25, gap_seconds: 600.0}] = Normals.for_services(rides, ["wk"])
  end
end
