# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# board_test.exs
# Checks the next trains, the delays and that the line states never get mixed up

defmodule Slowronto.Subway.BoardTest do
  # these tests touch nothing live so they can run beside others
  use ExUnit.Case, async: true

  # shorter names for the modules we use
  alias Slowronto.Subway.{Board, Delays, Trips}

  # any moment works
  @now 1_000_000

  # one train on a line, stops are like {"A", seconds from now}
  defp trip(line, stops),
    do: %{line: line, stops: for({id, wait} <- stops, do: %{stop_id: id, time: @now + wait})}

  # an alert about a line
  defp alert(effect, line), do: %{effect: effect, lines: [line]}

  # one part of line 1, from A to B or the other way
  defp part(changes) do
    direction = %{line: "1", platforms: {"A", "B"}}
    Map.merge(%{direction: direction, from: 0, to: 1}, Map.new(changes))
  end

  # a delay of some minutes, or no service
  defp slow(minutes, changes \\ []),
    do: part([kind: :slow, extra: minutes * 60, slowness: 2.3456] ++ changes)

  defp no_service, do: part(kind: :no_service, extra: 9999, slowness: 5)

  # a trip that took this many extra seconds
  defp measured(extra), do: part(normal: 165.7, extra: extra, long?: true)

  # builds a board, line 1 has trains planned unless the test says something else
  defp build(changes) do
    # the usual parts
    info = %{
      trips: [],
      trips_live?: true,
      alerts: [],
      lines: ["1"],
      times: %{{"1", "A", "B"} => %{ride_seconds: 90.0, gap_seconds: 151.4}},
      names: %{"A" => "First", "B" => "Second"},
      measured: [],
      delays: [],
      slowness: %{},
      schedule: 1,
      out_of_date: false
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

  test "one closed station does not stop the whole line" do
    # the alert from December 28 named both platforms of Broadview, and trains went past it all day
    # a line of four stations, with one platform for each way
    there = for {a, b} <- [{"A1", "B1"}, {"B1", "C1"}, {"C1", "D1"}], do: {"1", a, b}
    back = for {a, b} <- [{"D2", "C2"}, {"C2", "B2"}, {"B2", "A2"}], do: {"1", a, b}
    times = Map.new(there ++ back, &{&1, %{ride_seconds: 90.0, gap_seconds: 150.0}})
    names = for s <- ~w(A B C D), way <- ~w(1 2), into: %{}, do: {s <> way, "Station #{s}"}
    directions = Trips.directions(times)

    # the state of the line when an alert names these platforms, the way subway.ex does it
    state = fn stops ->
      alerts = [%{effect: :no_service, lines: ["1"], stops: stops}]
      delays = Delays.find(directions, [], alerts, names)

      build(
        trips: [trip("1", [{"A1", 60}])],
        times: times,
        names: names,
        alerts: alerts,
        delays: delays,
        slowness: Delays.line_slowness(directions, delays),
        measured: [measured(30)]
      ).lines["1"]
    end

    # one station, or two that are not next to each other
    assert state.(["B1", "B2"]) == :normal
    assert state.(["B1", "B2", "D1", "D2"]) == :normal
    # two neighbours, and an alert about the whole line
    assert state.(["B1", "B2", "C1", "C2"]) == :no_service
    assert state.([]) == :no_service
    # platforms we do not know could be anywhere, so we do not say that all is well
    assert state.(["X"]) == :no_service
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

  test "delays have station names and whole minutes, and the worst one is first" do
    # the other way around, a bit worse, on another line and with no trains
    back = %{line: "1", platforms: {"B", "A"}}
    other = %{line: "2", platforms: {"A", "B"}}
    delays = [slow(11), slow(14.4, direction: back), slow(12, direction: other), no_service()]

    assert build(delays: delays).delays == [
             # nobody knows how many minutes no trains cost you
             %{
               kind: :no_service,
               line: "1",
               from: "First",
               to: "Second",
               slowness: 5.0,
               minutes: nil
             },
             # the same part in both directions is only there once
             %{kind: :slow, line: "1", from: "Second", to: "First", slowness: 2.35, minutes: 14},
             %{kind: :slow, line: "2", from: "First", to: "Second", slowness: 2.35, minutes: 12}
           ]
  end

  test "trips have the normal time and the time right now, wait included" do
    # it is only a list to keep the message small
    assert build(measured: [measured(120)]).trips == %{"A" => ["Second", 166, 286]}
    # we did not see enough trains to know
    assert build(measured: [measured(nil)]).trips == %{"A" => ["Second", 166, nil]}
    # nobody can take it when there are no trains
    trips = build(measured: [measured(120)], delays: [no_service()]).trips
    assert trips == %{"A" => ["Second", 166, nil]}
  end

  test "a line is only slow or normal when we measured it" do
    # trains are coming in all of these
    trips = [trip("1", [{"A", 60}])]
    assert build(trips: trips, delays: [slow(14)]).lines == %{"1" => :slow}
    assert build(trips: trips, measured: [measured(30)]).lines == %{"1" => :normal}
    # half is enough, less is not
    nothing = measured(nil)
    assert build(trips: trips, measured: [measured(30), nothing]).lines == %{"1" => :normal}
    some = [measured(30), nothing, nothing]
    assert build(trips: trips, measured: some).lines == %{"1" => :running}
    # no service wins over slow, and without trains it is still no data
    alerts = [alert(:no_service, "1")]
    both = [slow(14), no_service()]
    assert build(trips: trips, delays: both, alerts: alerts).lines == %{"1" => :no_service}
    assert build(measured: [measured(30)]).lines == %{"1" => :no_data}
  end

  test "how slow a line is has two decimals" do
    assert build(slowness: %{"1" => 1.23456, "2" => 1}).slowness == %{"1" => 1.23, "2" => 1.0}
  end
end
