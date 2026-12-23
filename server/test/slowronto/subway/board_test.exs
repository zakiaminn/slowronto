# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# board_test.exs
# Checks the next trains and that the line states never get mixed up

defmodule Slowronto.Subway.BoardTest do
  # these tests touch nothing live so they can run beside others
  use ExUnit.Case, async: true

  # a shorter name for the module we test
  alias Slowronto.Subway.Board

  # any moment works
  @now 1_000_000

  # one train on a line, stops are like {"A", seconds from now}
  defp trip(line, stops),
    do: %{line: line, stops: for({id, wait} <- stops, do: %{stop_id: id, time: @now + wait})}

  # an alert about a line
  defp alert(effect, line), do: %{effect: effect, lines: [line]}

  # builds a board, line 1 has trains planned unless the test says something else
  defp build(changes) do
    # the usual parts
    info = %{
      trips: [],
      trips_live?: true,
      alerts: [],
      lines: ["1"],
      times: %{{"1", "A", "B"} => %{ride_seconds: 90.0, gap_seconds: 151.4}}
    }

    # put the test's own parts on top
    Board.build(Map.merge(info, Map.new(changes)), @now)
  end

  test "the next three trains come in order, without the ones that left" do
    # five trains in a random order, one is long gone and one is just leaving
    trips = for wait <- [600, -40, 120, -20, 300], do: trip("1", [{"A", wait}])
    # the first three that are left
    assert build(trips: trips).arrivals == %{"A" => [@now - 20, @now + 120, @now + 300]}
  end

  test "two trains in the same minute count once" do
    # the feed only knows whole minutes, so these two are the same minute
    trips = for wait <- [0, 0, 30, 60, 240], do: trip("1", [{"A", wait}])
    assert build(trips: trips).arrivals == %{"A" => [@now, @now + 60, @now + 240]}
  end

  test "the normal gap is in whole seconds" do
    # it comes from the platform trains leave from
    assert build([]).gaps == %{"A" => 151}
  end

  test "a line with trains is running, even with an alert about delays" do
    # a train and a delay alert
    trips = [trip("1", [{"A", 60}])]
    assert build(trips: trips).lines == %{"1" => :running}

    assert build(trips: trips, alerts: [alert(:significant_delays, "1")]).lines == %{
             "1" => :running
           }
  end

  test "an alert about no service wins over trains, but only for its own line" do
    # trains can still run on the rest of the line
    trips = [trip("1", [{"A", 60}])]
    assert build(trips: trips, alerts: [alert(:no_service, "1")]).lines == %{"1" => :no_service}
    assert build(trips: trips, alerts: [alert(:no_service, "2")]).lines == %{"1" => :running}
  end

  test "no trains planned is closed, and no trains seen is no data" do
    # nothing planned this hour, also when an old alert is still there
    assert build(times: %{}).lines == %{"1" => :closed}
    assert build(times: %{}, alerts: [alert(:no_service, "1")]).lines == %{"1" => :closed}
    # planned but none seen
    assert build([]).lines == %{"1" => :no_data}
    # not planned but still coming, like the last train of the night
    assert build(times: %{}, trips: [trip("1", [{"A", 60}])]).lines == %{"1" => :running}
  end

  test "old predictions are not used" do
    # a train that looks fine, from a feed that stopped
    board = build(trips: [trip("1", [{"A", 60}])], trips_live?: false)
    assert board.arrivals == %{}
    assert board.lines == %{"1" => :no_data}
  end

  test "trains that all left do not make a line look like it is running" do
    # line 6 sends old trains all day
    assert build(trips: [trip("1", [{"A", -100}])]).lines == %{"1" => :no_data}
  end
end
