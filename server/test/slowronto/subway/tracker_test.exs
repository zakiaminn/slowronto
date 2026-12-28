# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# tracker_test.exs
# Checks how trains are followed from platform to platform

defmodule Slowronto.Subway.TrackerTest do
  # these tests touch nothing live so they can run beside others
  use ExUnit.Case, async: true

  # a shorter name for the module we test
  alias Slowronto.Subway.Tracker

  # one train with stops like {"A", time}
  defp train(stops, vehicle \\ "101") do
    %{line: "1", vehicle_id: vehicle, stops: for({id, t} <- stops, do: %{stop_id: id, time: t})}
  end

  # adds downloads like {time, trains} one after the other, and gives back the trains
  defp follow(downloads) do
    Enum.reduce(downloads, Tracker.new(), fn {now, trains}, tracker ->
      Tracker.look(tracker, trains, now)
    end).trains
  end

  test "a train goes from coming to here to gone" do
    # it is a minute away, then there, then on its way to the next one
    trains =
      follow([
        {1000, [train([{"A", 1060}, {"B", 1180}])]},
        {1060, [train([{"A", 1060}, {"B", 1180}])]},
        {1120, [train([{"B", 1180}])]}
      ])

    assert trains == %{
             {"1", "101"} => %{"A" => {:gone, 1060, 1060}, "B" => {:coming, 1180, nil}}
           }
  end

  test "a train that is held keeps the time it got there, and the time we last saw it there" do
    # the feed says now for 10 minutes
    downloads = for now <- 1000..1600//60, do: {now, [train([{"A", now}, {"B", now + 120}])]}
    assert %{{"1", "101"} => %{"A" => {:here, 1000, 1600}}} = follow(downloads)
    # both stay when it leaves
    left = follow(downloads ++ [{1660, [train([{"B", 1780}])]}])
    assert %{{"1", "101"} => %{"A" => {:gone, 1000, 1600}}} = left
  end

  test "a stop that leaves the feed long before its time was not reached" do
    # it was 5 minutes away and then the train was gone, so it never got there
    assert follow([{1000, [train([{"A", 1300}])]}, {1030, []}]) == %{}
    # this one was so close that it must have been there
    trains = follow([{1000, [train([{"A", 1060}])]}, {1030, []}])
    assert trains == %{{"1", "101"} => %{"A" => {:gone, 1030, 1030}}}
  end

  test "a new round is not mixed up with the last one" do
    # it was at A, and 20 minutes later it is on its way there again
    looks = for now <- 1060..2200//60, do: {now, [train([{"B", 9000}])]}
    trains = follow([{1000, [train([{"A", 1000}])]}] ++ looks ++ [{2260, [train([{"A", 2500}])]}])
    assert %{"A" => {:coming, 2500, nil}} = trains[{"1", "101"}]
  end

  test "after 5 minutes without news it starts over" do
    # the old place would be a guess
    trains = follow([{1000, [train([{"A", 1000}])]}, {1400, [train([{"B", 1460}])]}])
    assert trains == %{{"1", "101"} => %{"B" => {:coming, 1460, nil}}}
    # the same when the clock of the feed jumps back
    trains = follow([{9000, [train([{"A", 9000}])]}, {1400, [train([{"B", 1460}])]}])
    assert trains == %{{"1", "101"} => %{"B" => {:coming, 1460, nil}}}
  end

  test "trains without a vehicle are left out, because we could not follow them" do
    # no id, an empty one, and no place for it at all
    trains = [train([{"A", 1000}], nil), train([{"A", 1000}], ""), %{line: "1", stops: []}]
    assert follow([{1000, trains}]) == %{}
  end

  test "places from more than an hour ago are forgotten" do
    # one stop, and then only news about another train
    later = for now <- 1060..4720//60, do: {now, [train([{"B", now}], "102")]}
    trains = follow([{1000, [train([{"A", 1000}])]} | later])
    assert Map.keys(trains) == [{"1", "102"}]
  end
end
