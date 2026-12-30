# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# delays_test.exs
# Checks what counts as a delay, with a made-up line sent in the real feed format

defmodule Slowronto.Subway.DelaysTest do
  # these tests touch nothing live so they can run beside others
  use ExUnit.Case, async: true

  # shorter names for the modules we use
  alias Slowronto.MadeUpLine
  alias Slowronto.Subway.{Delays, History, Trips}

  # finds the delays on the made-up line after some minutes, trains are 2 minutes apart
  # and there is one every 4 minutes, so a normal trip of 4 stations takes 10 minutes
  defp delays(minutes, changes \\ [], alerts \\ []) do
    directions = MadeUpLine.directions()
    trips = minutes |> MadeUpLine.history(changes) |> History.trips(directions)
    Delays.find(directions, trips, alerts)
  end

  # an alert that says there are no trains at these platforms
  defp no_service(stops, line \\ "1"), do: %{effect: :no_service, lines: [line], stops: stops}

  test "normal service has no delays, and every trip we can see is on time" do
    assert delays(60) == []
    # the extra time of every trip that was measured
    trips = 60 |> MadeUpLine.history() |> History.trips(MadeUpLine.directions())
    extras = for %{extra: extra} when extra != nil <- trips, do: extra
    # all but the last one, because trains sit at the end of the line
    assert length(extras) == 11
    assert Enum.all?(extras, &(abs(&1) < 60))
  end

  test "a slow ride is found where it is, with the minutes that were lost" do
    # every ride from P4 to P8 takes 3 minutes longer, so 12 in all
    assert [%{kind: :slow, from: 4, to: 8} = delay] = delays(60, slow: {4, 8, 180})
    assert_in_delta delay.extra, 720, 60
    # 10 normal minutes and 12 extra ones
    assert_in_delta delay.slowness, 2.2, 0.1
  end

  test "a line as short as Line 4 can be measured too" do
    # only the first five platforms, so the whole ride is 8 minutes and trains sit at both ends
    times = Map.filter(MadeUpLine.times(), fn {{_, _, to}, _} -> to in ~w(P1 P2 P3 P4) end)
    directions = Trips.directions(times)
    find = fn history -> Delays.find(directions, History.trips(history, directions), []) end

    # the same trains on the short line
    short = fn changes -> MadeUpLine.history(60, [directions: directions] ++ changes) end
    assert find.(short.([])) == []
    assert %{extra: extra} = hd(History.trips(short.([]), directions))
    assert abs(extra) < 60
    # 12 more minutes on the ride from P2 to P3, or more because the trains behind it have to wait
    assert [%{from: 0, to: 4} = delay] = find.(short.(slow: {2, 3, 720}))
    assert delay.extra > 660
    # everyone is held at P1 for 15 minutes, right after the start of the line
    held = MadeUpLine.history(64, directions: directions, hold: {1, 45, 60})
    assert [%{extra: extra} | _] = find.(held)
    assert extra > 600
  end

  test "a small slowdown is not shown" do
    # 4 minutes in all happens every rush hour
    assert delays(60, slow: {4, 8, 60}) == []
  end

  test "trains that are held are found, even though the feed says they are on time" do
    # everyone waits at P5 from minute 40 to minute 55
    hold = [hold: {5, 40, 55}]
    # nothing yet after 5 minutes
    assert delays(45, hold) == []
    # after 15 minutes the part after P5 is slow, by about that much
    assert %{from: 5, extra: extra} = Enum.max_by(delays(55, hold), & &1.extra)
    assert extra > 840 and extra < 1200
    # and 20 minutes after it ended all is well
    assert delays(75, hold) == []
  end

  test "a long gap between trains is found" do
    # six trains never came, so there are 28 minutes between two trains and not 4
    delays = delays(50, missing: 6..11)
    assert delays != []
    # you wait half of that, which is 14 minutes and not 2
    for delay <- delays, do: assert_in_delta(delay.extra, 720, 60)
    # it is one gap and not two, so the whole line is only 12 minutes slower than its normal 24
    slowness = Delays.line_slowness(MadeUpLine.directions(), delays)
    assert_in_delta slowness["1"], 1.5, 0.05
  end

  test "one odd prediction does not move the map" do
    # one download says every train is 30 minutes later than it is
    late = fn
      trips, 50.0 ->
        for trip <- trips,
            do: %{trip | stops: Enum.map(trip.stops, &%{&1 | time: &1.time + 1800})}

      trips, _minute ->
        trips
    end

    for minutes <- [50, 50.5, 51, 53, 55], do: assert(delays(minutes, edit: late) == [])
  end

  test "empty downloads do not matter" do
    # two of every three are empty, like on a bad morning
    empty = fn trips, minute -> if rem(round(minute * 2), 3) == 0, do: trips, else: [] end
    assert delays(60, edit: empty) == []
    # a slow ride is still found
    assert [%{from: 4, to: 8} = delay] = delays(60, edit: empty, slow: {4, 8, 180})
    assert_in_delta delay.extra, 720, 90
  end

  test "a parked train that others pass is not a delay" do
    # train 99 sits at P6 all day
    parked = fn trips, minute ->
      now = MadeUpLine.at(minute)
      stops = for place <- 6..10, do: %{stop_id: "P#{place}", time: now + (place - 6) * 120}
      [%{line: "1", vehicle_id: "99", trip_id: "parked", stops: stops} | trips]
    end

    assert delays(60, edit: parked) == []
  end

  # the directions when the first train of the day leaves P0 at this minute
  defp opening(minute) do
    first =
      for place <- 0..12, into: %{}, do: {{"1", "P#{place}"}, MadeUpLine.at(minute + place * 2)}

    Trips.directions(MadeUpLine.times(), first)
  end

  test "trains that wait for the first planned time are not a delay" do
    # one train drives to P3 early, waits there from minute 2 to minute 26, and then goes on
    # it leaves P3 exactly when the first train is planned there
    find = fn directions, minutes ->
      history =
        for minute <- 0..minutes, reduce: History.new() do
          history ->
            now = MadeUpLine.at(minute)
            leaves = fn place -> if place < 4, do: (place - 2) * 2, else: 26 + (place - 3) * 2 end
            # the feed says it is at P3 the whole time it waits there
            time = fn place ->
              if place == 3, do: min(max(minute, 2), 26), else: leaves.(place)
            end

            stops = for place <- 2..11, time.(place) >= minute, do: {place, time.(place)}
            stops = for {place, at} <- stops, do: %{stop_id: "P#{place}", time: MadeUpLine.at(at)}
            train = %{line: "1", vehicle_id: "7", trip_id: "first", stops: stops}
            History.add(history, directions, if(stops == [], do: [], else: [train]), now)
        end

      Delays.find(directions, History.trips(history, directions), [])
    end

    # without the first planned times it looks like a slow ride
    assert find.(MadeUpLine.directions(), 38) != []
    # with them it never does
    for minutes <- [10, 20, 26, 30, 34, 38], do: assert(find.(opening(20), minutes) == [])
  end

  test "the time before the first planned train is not a long wait" do
    # one train without passengers goes at minute 0, and the first real one is planned at minute 28
    changes = [missing: 1..6]
    minutes = [30, 32, 34, 36, 40]

    find = fn directions, minute ->
      history = MadeUpLine.history(minute, [directions: directions] ++ changes)
      Delays.find(directions, History.trips(history, directions), [])
    end

    # without the first planned times it looks like a gap of 28 minutes
    assert Enum.any?(minutes, &(find.(MadeUpLine.directions(), &1) != []))
    # with them it never does
    for minute <- minutes, do: assert(find.(opening(28), minute) == [])
  end

  test "a first train that gets stuck on the way is still found" do
    # the first train of the day is on time until P5, and then it is held for 15 minutes
    directions = opening(0)
    history = MadeUpLine.history(25, directions: directions, hold: {5, 8, 25})
    assert [_ | _] = found = Delays.find(directions, History.trips(history, directions), [])
    assert Enum.any?(found, &(&1.extra > 600))
  end

  test "a train that was parked all night is not hours late in the morning" do
    directions = MadeUpLine.directions()
    # it is at P5 for five hours, and then it goes one platform further every 2 minutes
    history =
      for minute <- 0..311, reduce: History.new() do
        history ->
          now = MadeUpLine.at(minute)

          times =
            for place <- 5..11, do: {place, MadeUpLine.at(min(minute, 300) + (place - 5) * 2)}

          stops = for {place, time} <- times, time >= now, do: %{stop_id: "P#{place}", time: time}
          train = %{line: "1", vehicle_id: "7", trip_id: "early", stops: stops}
          History.add(history, directions, [train], now)
      end

    trips = History.trips(history, directions)
    # the ride after P5 was measured and is fine
    assert Enum.any?(trips, &(&1.extra != nil))
    assert Delays.find(directions, trips, []) == []
  end

  test "a train that waits in the middle of the line for the subway to open is not a delay" do
    directions = MadeUpLine.directions()
    # it is at P4 for 20 minutes, and then it goes one platform further every 2 minutes
    history =
      for minute <- 0..33, reduce: History.new() do
        history ->
          now = MadeUpLine.at(minute)

          times =
            for place <- 4..11, do: {place, MadeUpLine.at(min(minute, 20) + (place - 4) * 2)}

          stops = for {place, time} <- times, time >= now, do: %{stop_id: "P#{place}", time: time}
          train = %{line: "1", vehicle_id: "7", trip_id: "first", stops: stops}
          history = History.add(history, directions, [train], now)
          # not while it waits, not on the way and not after it
          assert Delays.find(directions, History.trips(history, directions), []) == []
          history
      end

    # its ride was still measured, from the platform after that
    extras =
      for %{extra: extra} when extra != nil <- History.trips(history, directions), do: extra

    assert extras != []
    assert Enum.all?(extras, &(abs(&1) < 60))
  end

  # a morning where trains start at one platform every few minutes, and the feed only has them after they left
  # the first train from P0 is in the feed the whole time, so it looks like the only one that comes
  defp first_trains(minutes, joins, platform \\ 6, directions \\ MadeUpLine.directions()) do
    # each train, the platform it starts at, the minute it leaves and the minute the feed has it
    trains = [
      {"far", 0, 45, 0} | for(leaves <- joins, do: {"join #{leaves}", platform, leaves, leaves})
    ]

    history =
      for half <- 0..(minutes * 2), minute = half / 2, reduce: History.new() do
        history ->
          now = MadeUpLine.at(minute)

          trips =
            for {vehicle, first, leaves, seen} <- trains,
                minute >= seen,
                # every platform it did not get to yet
                stops =
                  for(
                    place <- first..12,
                    time = MadeUpLine.at(leaves + (place - first) * 2),
                    time >= now,
                    do: %{stop_id: "P#{place}", time: time}
                  ),
                stops != [],
                do: %{line: "1", vehicle_id: vehicle, trip_id: vehicle, stops: stops}

          History.add(history, directions, trips, now)
      end

    trips = History.trips(history, directions)
    # the ride after that platform has to be measured, or finding nothing would mean nothing
    assert Enum.any?(trips, &(&1.from >= platform and &1.extra != nil))
    Delays.find(directions, trips, [])
  end

  test "trains that join in the middle of the line are not a delay before we can see them" do
    # one every 6 minutes, like at Wilson on Sunday, December 27
    for minutes <- 15..50//5,
        do: assert(first_trains(minutes, Enum.to_list(0..42//6)) == [])
  end

  test "trains can also join at the first platform when that is not the real end of the line" do
    # like at Sheppard West on Tuesday, December 29, before the trains from Finch got there
    joins = Enum.to_list(0..42//6)
    # at another hour trains come to P0 from further back
    inside = Trips.directions(MadeUpLine.times(), %{}, MapSet.new([{"1", "P0"}]))
    for minutes <- 15..40//5, do: assert(first_trains(minutes, joins, 0, inside) == [])
    # at the real end of a line the feed has every train, so there the long gap is believed
    assert first_trains(20, joins, 0) != []
    # and when nobody comes for a long time it is still found
    assert [_ | _] = first_trains(35, [0, 6], 0, inside)
  end

  test "a long gap is still found where trains join in the middle of the line" do
    # the last one left at minute 6, and nobody comes for 39 minutes
    delays = first_trains(40, [0, 6])
    assert [_ | _] = delays
    # all of them are after the platform where trains join
    assert Enum.all?(delays, &(&1.to > 6))
  end

  # trains that turn around at P0, where the feed says for 14 minutes that they are at P1 already
  # they leave every 4 minutes like normal, and slow adds seconds to the rides from P1 to P5
  # gives back the extra seconds of the whole trip from P0, and the delays
  defp turning_around(minutes, slow \\ 0) do
    directions = MadeUpLine.directions()
    # the seconds from P1 to each platform
    ride = fn place -> (place - 1) * 120 + min(place - 1, 4) * slow end

    history =
      for half <- 0..(minutes * 2), minute = half / 2, reduce: History.new() do
        history ->
          now = MadeUpLine.at(minute)

          trips =
            for number <- 0..20,
                # when it really leaves P1
                leaves = MadeUpLine.at(number * 4),
                now >= leaves - 14 * 60,
                # while it waits the feed says it is at P1 now, so all its times move with the clock
                starts = min(leaves, now),
                stops =
                  for(
                    place <- 1..12,
                    time = starts + ride.(place),
                    time >= now,
                    do: %{stop_id: "P#{place}", time: time}
                  ),
                stops != [],
                do: %{line: "1", vehicle_id: "#{number}", trip_id: "#{number}", stops: stops}

          History.add(history, directions, trips, now)
      end

    trips = History.trips(history, directions)
    {hd(trips).extra, Delays.find(directions, trips, [])}
  end

  test "a train that is still turning around at the end of the line is not a delay" do
    # like at Mount Dennis on Sunday, December 27
    for minutes <- 30..60//5 do
      assert {extra, []} = turning_around(minutes)
      # the trip was measured and is on time
      assert_in_delta extra, 0, 60
    end
  end

  test "a slow ride right after the end of the line is still found" do
    # the trip from P0 has 3 of the rides that take 4 minutes longer
    assert {extra, [_ | _]} = turning_around(60, 240)
    assert_in_delta extra, 720, 60
  end

  test "trains that are held right after the end of the line are found" do
    # everyone waits at P1 from minute 40 to minute 55, so nobody leaves it for a long time
    delays = delays(57, hold: {1, 40, 55})
    assert %{from: from, extra: extra} = Enum.max_by(delays, & &1.extra)
    assert from in 0..1
    assert extra > 600
    # and 20 minutes after it ended all is well
    assert delays(77, hold: {1, 40, 55}) == []
  end

  test "times from weeks ago never turn into a delay" do
    # Line 6 really sent these, the feed reader throws them out but this has to be safe too
    ancient = fn trips, _minute ->
      for trip <- trips,
          do: %{trip | stops: Enum.map(trip.stops, &%{&1 | time: &1.time - 1_900_000})}
    end

    assert delays(60, edit: ancient) == []
  end

  test "a slow line that loses all its trains is not called slow any more" do
    slow = {4, 8, 180}
    # one other line keeps the feed going
    other = %{line: "2", vehicle_id: "1", trip_id: "other", stops: [%{stop_id: "X", time: 0}]}
    gone = fn trips, minute -> if minute > 60, do: [other], else: trips end
    assert [_] = delays(60, slow: slow, edit: gone)
    assert delays(64, slow: slow, edit: gone) == []
  end

  test "a part with no service is always the slowest, and the rest is not touched" do
    assert [part] = delays(60, [], [no_service(["P3", "P4", "P5", "some other line"])])
    assert %{kind: :no_service, from: 3, to: 5, slowness: 5} = part
    # two parts with trains between them
    parts = delays(60, [], [no_service(["P1", "P2"]), no_service(["P8", "P9", "P10"])])
    assert parts |> Enum.map(&{&1.from, &1.to}) |> Enum.sort() == [{1, 2}, {8, 10}]
  end

  test "a platform that the TTC forgot does not cut a part with no service in two" do
    # the same stations both ways, trains go from P0 to P12 and from Q12 to Q0
    ride = %{ride_seconds: 120, gap_seconds: 240}
    back = for n <- 1..12, into: %{}, do: {{"1", "Q#{n}", "Q#{n - 1}"}, ride}
    directions = MadeUpLine.times() |> Map.merge(back) |> Trips.directions()
    names = for n <- 0..12, side <- ~w(P Q), into: %{}, do: {"#{side}#{n}", "Station #{n}"}

    find = fn stops ->
      for part <- Delays.find(directions, [], [no_service(stops)], names) do
        platform = &elem(part.direction.platforms, &1)
        {platform.(part.from), platform.(part.to)}
      end
    end

    # like the alert for Line 5 on December 23, one is missing in the middle and one at the end
    stops = ~w(P3 P4 P6 P7 Q7 Q6 Q5 Q4)
    assert Enum.sort(find.(stops)) == [{"P3", "P7"}, {"Q7", "Q3"}]
    # an alert about one way does not stop the trains the other way
    assert find.(~w(P3 P4 P5)) == [{"P3", "P5"}]
    # also when they share the platform at the end
    assert find.(~w(P10 P11 P12 Q12)) == [{"P10", "P12"}]
  end

  test "an alert without platforms is about the whole line" do
    assert [%{kind: :no_service, from: 0, to: 12} = part] = delays(60, [], [no_service([])])
    assert Delays.line_slowness(MadeUpLine.directions(), [part]) == %{"1" => 5}
  end

  test "other alerts do not stretch the map" do
    # a closed station that trains still go past, another line, and another kind of alert
    assert delays(60, [], [no_service(["P4"])]) == []
    assert delays(60, [], [no_service(["P4", "P5"], "2")]) == []
    assert delays(60, [], [%{no_service(["P4", "P5"]) | effect: :significant_delays}]) == []
  end

  test "a slow part and a part with no service never overlap" do
    # the same trains are slow and gone
    parts = delays(60, [slow: {4, 8, 180}], [no_service(["P6", "P7"])])
    assert [%{kind: :no_service, from: 6, to: 7}] = parts
  end

  test "no trains and no schedule are fine too" do
    directions = MadeUpLine.directions()
    # nothing seen yet, so nothing is known
    trips = History.trips(History.new(), directions)
    assert Enum.all?(trips, &(&1.extra == nil))
    assert Delays.find(directions, trips, []) == []
    # every line is normal as long as nothing says it is not
    assert Delays.line_slowness(directions, []) == %{"1" => 1}
    # at night there are no normal times
    assert Trips.directions(%{}) == []
    assert Delays.find([], [], [no_service([])]) == []
    assert Delays.line_slowness([], []) == %{}
  end

  test "a line that goes in a circle does not go on forever" do
    # after C the trains go back to B, which no real schedule should say
    ride = %{ride_seconds: 60, gap_seconds: 60}
    times = %{{"1", "A", "B"} => ride, {"1", "B", "C"} => ride, {"1", "C", "B"} => ride}
    assert [%{line: "1", last: last}] = Trips.directions(times)
    assert last in 1..3
  end

  test "the same download never counts twice" do
    # the timer can go off when there is nothing new
    history = MadeUpLine.history(20)
    now = history.tracker.looked_at
    assert History.add(history, MadeUpLine.directions(), [], now) == history
  end
end
