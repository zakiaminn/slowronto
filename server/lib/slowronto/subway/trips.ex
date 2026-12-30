# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# trips.ex
# Measures how much longer than normal a short trip takes right now, starting from every platform
# a trip is the wait for a train and then a ride of about 8 normal minutes, which is 3 to 6 stations

defmodule Slowronto.Subway.Trips do
  # finds the middle value of a list
  import Slowronto.Schedule.Normals, only: [median: 1]

  # how many normal seconds a ride has to be, one pair of stations is too jumpy to trust
  @ride 480
  # the median is over this many seconds
  @memory 300
  # two trains closer than this many seconds are the same one, the feed only counts whole minutes
  @same_train 45
  # a ride that ended more than this many seconds ago says nothing about right now
  @old_ride 1800
  # a train that got to a platform longer ago than this was parked there, for example all night
  @parked 3600
  # a run that we saw start longer ago than this may have started further back, we forget old places
  @joined 3000

  # a train that left more than this many seconds before the first planned one had no passengers
  @early 120

  # the same in minutes, for the page that explains how this works
  def ride_minutes, do: div(@ride, 60)
  def memory_minutes, do: div(@memory, 60)

  # turns the normal times of this hour into directions, one for each line and way to go
  # first_trains says when the first train of the day is planned at each {line, platform}
  # all_day has every {line, platform} that trains come to from another one at any hour of the day
  def directions(times, first_trains \\ %{}, all_day \\ MapSet.new()) do
    # where trains go from each platform, sorted so the answer is always the same
    next =
      times |> Enum.sort() |> Map.new(fn {{line, a, b}, normal} -> {{line, a}, {b, normal}} end)

    # the platforms trains come to from another one
    reached = MapSet.new(times, fn {{line, _from, to}, _normal} -> {line, to} end)

    # a direction starts at a platform nobody comes to
    for {line, first} = start <- Enum.sort(Map.keys(next)), start not in reached do
      # every platform, the normal seconds from the first one, and the normal gap there
      stops = walk(next, line, first, 0)
      platforms = Enum.map(stops, &elem(&1, 0))

      %{
        line: line,
        platforms: List.to_tuple(platforms),
        # the place of each platform, the first one is 0
        places: platforms |> Enum.with_index() |> Map.new(),
        clock: stops |> Enum.map(&elem(&1, 1)) |> List.to_tuple(),
        gaps: stops |> Enum.map(&elem(&1, 2)) |> List.to_tuple(),
        # when the first train is planned at each platform, or nil when we do not know
        opens: platforms |> Enum.map(&first_trains[{line, &1}]) |> List.to_tuple(),
        # true when the first platform is not the real end of the line, only the first one this hour
        # early in the morning that is Sheppard West, where trains come out of the yard
        inside?: start in all_day,
        last: length(platforms) - 1
      }
    end
  end

  # follows the trains to the end of the line
  defp walk(next, line, here, clock) do
    # take each platform out when we use it, so we can never go in a circle
    case Map.pop(next, {line, here}) do
      # nothing after this one
      {nil, _next} ->
        [{here, clock, nil}]

      # one step further
      {{there, normal}, next} ->
        [{here, clock, normal.gap_seconds} | walk(next, line, there, clock + normal.ride_seconds)]
    end
  end

  # measures every trip once, trains come from the tracker
  # gives back a map from {line, platform} to the extra seconds for the ride and for the wait
  def look(directions, trains, now) do
    for direction <- directions,
        # without any train to follow we would only repeat old news
        trains?(direction, trains),
        # the trains on this side of this line
        runs = runs(direction, trains, now),
        # a train that others passed is parked, it must not count
        parked = parked(runs),
        # the places where trains start in the middle of the line
        joins = joins(direction, trains, now),
        # the time a train waited to start its run is not part of a ride
        runs = Enum.map(runs, &%{&1 | stops: under_way(&1.stops)}),
        moving = Enum.reject(runs, &(&1.train in parked)),
        from <- 0..(direction.last - 1),
        into: %{} do
      # the extra seconds, each one is nil when we cannot tell
      extra = %{
        ride: ride(direction, runs, moving, from, trip_end(direction, from), now),
        wait: wait(direction, trains, parked, from, seen_until(direction, joins, from, now))
      }

      {{direction.line, elem(direction.platforms, from)}, extra}
    end
  end

  # keeps the looks from the last few minutes
  def recent(looks, now),
    do: Enum.filter(looks, fn {at, _look} -> (now - at) in 0..(@memory - 1) end)

  # puts the last few looks together into one answer for every trip
  def settle(directions, looks) do
    for direction <- directions, from <- 0..(direction.last - 1) do
      # where it goes
      to = trip_end(direction, from)
      # what we saw for it each time
      seen = for {_at, look} <- looks, do: look[{direction.line, elem(direction.platforms, from)}]
      # the normal ride, and half a gap is the normal wait
      ride = elem(direction.clock, to) - elem(direction.clock, from)
      normal = ride + elem(direction.gaps, from) / 2

      %{
        direction: direction,
        from: from,
        to: to,
        normal: normal,
        extra: extra(seen),
        # trips near the end of a line are too short to call a line slow, but fine to show
        long?: ride >= @ride or {from, to} == {0, direction.last}
      }
    end
  end

  # the middle ride and the middle wait, or nil when we did not see enough rides
  defp extra(seen) do
    case middle(seen, :ride) do
      nil -> nil
      # a wait we cannot see is called normal
      ride -> ride + (middle(seen, :wait) || 0)
    end
  end

  # the middle value, if at least half of the looks have one
  defp middle(seen, part) do
    values = for %{^part => value} when value != nil <- seen, do: value
    if values != [] and length(values) * 2 >= length(seen), do: median(values)
  end

  # the first place that is a long enough ride away, or the end of the line
  defp trip_end(%{clock: clock, last: last}, from) do
    Enum.find((from + 1)..last, last, &(elem(clock, &1) - elem(clock, from) >= @ride))
  end

  # true if any train is at a platform of this direction or on its way to one
  defp trains?(direction, trains) do
    Enum.any?(trains, fn {{line, _vehicle}, places} ->
      line == direction.line and here?(direction, places)
    end)
  end

  # true if this train is in this direction right now, false when it turned around or went to bed
  defp here?(direction, places),
    do: Enum.any?(places, fn {id, {state, _, _}} -> state != :gone and direction.places[id] end)

  # what each train did on its newest run in this direction
  defp runs(direction, trains, now) do
    # when each train was last at the first stop after the start of the line
    left = left(direction, trains)

    for {{line, _vehicle} = train, places} <- trains, line == direction.line do
      # everywhere it has been, newest first, with nil for platforms of the other direction
      been =
        for(
          {id, {state, time, seen}} <- places,
          state != :coming and now - time <= @parked,
          place <- [direction.places[id]],
          # before the first planned train nobody can ride, so that does not count
          time = opened(direction, place, time, seen),
          do: visit(direction, place, time, seen, Map.delete(left, train))
        )
        |> Enum.sort(:desc)

      %{
        train: train,
        stops: newest_run(been, direction.last),
        here?: here?(direction, places)
      }
    end
    # some trains have not been anywhere here yet
    |> Enum.reject(&(&1.stops == []))
  end

  # when a visit started to count, or nil when the train left before the first planned one
  # trains drive to their first station early and wait there, and that is not a delay
  defp opened(direction, place, time, seen) do
    case place && elem(direction.opens, place) do
      # we do not know when the first one is planned, or it is the other direction
      nil -> time
      opens when seen < opens - @early -> nil
      # it waited until the first planned time, or it left a bit before that
      opens -> opens |> max(time) |> min(seen)
    end
  end

  # when each train was last at place 1, as a map from train to time
  defp left(direction, trains) do
    for {{line, _vehicle} = train, places} <- trains,
        line == direction.line,
        {id, {state, _time, seen}} <- places,
        state != :coming and direction.places[id] == 1,
        into: %{},
        do: {train, seen}
  end

  # the time and the place of a visit, and the time is when the train got there
  # but the feed can say a train is at place 1 for minutes while it still turns around at the end
  # it is only late there when it leaves more than a normal gap after the train in front of it
  defp visit(%{last: last} = direction, 1, time, seen, others) when last > 1 do
    case for({_train, left} <- others, left <= seen, do: left) do
      # it is the first one, so nobody can say if it was late
      [] ->
        {seen, 1}

      # the time it should have left, but never before it got there or after it left
      before ->
        should = Enum.max(before) + elem(direction.gaps, 1)
        {should |> min(seen) |> max(time), 1}
    end
  end

  # everywhere else we can believe the feed
  defp visit(_direction, place, time, _seen, _others), do: {time, place}

  # walks back in time from the newest stop, and gives back the run from its start
  defp newest_run(been, last) do
    been
    # skip what it did after this run
    |> Enum.drop_while(fn {_time, place} -> place == nil end)
    # stop at the other direction, or when the place goes up because that was the round before
    |> Enum.reduce_while([], fn
      {_time, nil}, run -> {:halt, run}
      {time, place}, [{next, _} | _] = run when place < next -> {:cont, [{place, time} | run]}
      {time, place}, [] -> {:cont, [{place, time}]}
      # two platforms in the same minute can be in the wrong order
      {time, _place}, [{_, after_it} | _] = run when after_it - time < 60 -> {:cont, run}
      _older_round, run -> {:halt, run}
    end)
    # trains sit at both ends of a line for a while, so those times mean nothing
    |> Enum.reject(fn {place, _time} -> place in [0, last] end)
  end

  # a run that starts in the middle of the line starts with a train that waited there
  # the first ones in the morning do that for 20 minutes at places like Greenwood and Eglinton
  # the first platform of a line is already gone here, so a run from there starts at place 1
  defp under_way([{place, _time} | rest]) when place > 1, do: rest
  defp under_way(stops), do: stops

  # the places where trains started a run in the middle of the line, sorted
  # the feed only has those trains when they leave, so more of them can come at any time
  defp joins(direction, trains, now) do
    for {{line, _vehicle}, places} <- trains,
        line == direction.line,
        # everywhere it was or will be in this direction, with the time
        stops =
          for(
            {id, {_state, time, _seen}} <- places,
            place = direction.places[id],
            do: {time, place}
          ),
        stops != [],
        # where it was first
        {time, place} = Enum.min(stops),
        # a run from the start of the line can begin at place 1, because the first one is left out
        # but when the line really starts further back, trains can join at those two as well
        place > 1 or direction.inside?,
        place < direction.last,
        now - time <= @joined,
        uniq: true,
        do: place
  end

  # until when we know every train that gets to this place, or nil when we know them all
  # a train that joins further back still has to drive here, so it cannot be here before that
  defp seen_until(direction, joins, from, now) do
    case Enum.filter(joins, &(&1 <= from)) do
      [] -> nil
      before -> now + normal(direction, Enum.max(before), from)
    end
  end

  # trains stay in order on a track, so one that others passed is not in service
  defp parked(runs) do
    # everyone who was at each place, and how far they got
    visits =
      for(
        %{train: train, stops: stops} <- runs,
        {place, time} <- stops,
        do: {place, time, train, stops}
      )
      |> Enum.group_by(&elem(&1, 0))

    for %{train: train, stops: stops} <- runs,
        {place, time} = List.last(stops),
        # someone came after it and is further now
        Enum.any?(visits[place], fn {_place, later, other, theirs} ->
          other != train and later > time and elem(List.last(theirs), 0) > place
        end),
        into: MapSet.new(),
        do: train
  end

  # the extra seconds for the ride, or nil when no train can tell us
  defp ride(direction, runs, moving, from, to, now) do
    # the last train that made the whole trip
    done =
      runs
      |> Enum.map(&finished(direction, &1, from, to))
      |> Enum.filter(&(&1 && now - &1.got_there <= @old_ride))
      |> Enum.max_by(& &1.got_there, fn -> nil end)

    # the trains behind it that are still on the way, and how late they are already
    late =
      for run <- moving,
          run.here?,
          %{started: started, extra: extra} <- [on_the_way(direction, run, from, to, now)],
          done == nil or started > done.started,
          do: extra

    case {done, Enum.max(late, fn -> nil end)} do
      # a train that is not late yet can still get late, so it does not count
      {nil, extra} when extra == nil or extra <= 0 -> nil
      {nil, extra} -> extra
      {done, nil} -> done.extra
      # a train that already lost more time than the last one lost knows better
      {done, extra} -> max(done.extra, extra)
    end
  end

  # how a train did if it got to the end of the trip, or nil
  defp finished(direction, %{stops: stops}, from, to) do
    # the ends of the line are not measured, so the places next to them are good enough
    goal = min(to, direction.last - 1)
    # the part that can be measured, on a short line this is a lot less than the whole ride
    possible = normal(direction, max(from, 1), goal)

    with [{first, started} | _] = part <- part(stops, from, to),
         {place, got_there} = List.last(part),
         # it got to the goal, or went past it
         true <- place >= goal or elem(List.last(stops), 0) > place,
         # we saw at least half of that part, and more than one platform
         ridden when ridden > 0 and ridden * 2 >= possible <- normal(direction, first, place) do
      %{started: started, got_there: got_there, extra: got_there - started - ridden}
    else
      _ -> nil
    end
  end

  # how late a train is that is still on this trip, or nil if it is not on it
  defp on_the_way(direction, %{stops: stops}, from, to, now) do
    with [{first, started} | _] = part <- part(stops, from, to),
         {place, time} = List.last(part),
         # it did not get further than this
         true <- place < min(to, direction.last - 1) and List.last(stops) == {place, time} do
      # the time since the last platform only counts when it is longer than normal
      stuck = max(0, now - time - normal(direction, place, place + 1))
      %{started: started, extra: time - started - normal(direction, first, place) + stuck}
    else
      _ -> nil
    end
  end

  # the stops of a run that are on this trip
  defp part(stops, from, to), do: Enum.filter(stops, fn {place, _time} -> place in from..to end)

  # the normal seconds between two places
  defp normal(%{clock: clock}, from, to), do: elem(clock, to) - elem(clock, from)

  # nobody knows how long people wait at the first platform, trains sit there
  defp wait(_direction, _trains, _parked, 0, _seen_until), do: nil

  # the extra seconds for the wait, which is half of the gap between trains
  defp wait(direction, trains, parked, from, seen_until) do
    platform = elem(direction.platforms, from)
    normal = elem(direction.gaps, from)
    # the day starts one normal gap before the first planned train, so that one is on time
    # nil is when we do not know it, and then every time below stays as it is
    opens = elem(direction.opens, from)
    start = opens && opens - normal

    # when each train gets or got to this platform
    visits =
      for {{line, _} = train, %{^platform => {state, time, _seen}}} <- trains,
          line == direction.line,
          state != :coming or train not in parked,
          # a train from before the start of the day had no passengers
          do: {state, if(start, do: max(time, start), else: time)}

    # the last train that was here, and the next two
    last = for({state, time} <- visits, state != :coming, do: time) |> Enum.max(fn -> nil end)
    next = for({:coming, time} <- visits, do: time) |> Enum.sort() |> next_two()

    # the gap we are in, and the one after it
    times = if last, do: [last | next], else: next

    gaps =
      times
      |> Enum.zip(Enum.drop(times, 1))
      |> Enum.map(&gap(&1, seen_until, normal))
      |> Enum.filter(&(&1 > 0))

    # without a next train we cannot tell
    if next != [] and gaps != [] do
      # more people end up waiting in a long gap than in a short one, so long gaps count for more
      gap = Enum.sum(Enum.map(gaps, &(&1 * &1))) / Enum.sum(gaps)
      (gap - normal) / 2
    end
  end

  # the seconds between two trains, when no other train can come between them
  defp gap({one, two}, seen_until, _normal) when seen_until == nil or two <= seen_until,
    do: two - one

  # another train can still join before the second one, so only the part we are sure of counts
  # and only when that is already longer than normal, because a short part says nothing
  defp gap({one, _two}, seen_until, normal) do
    sure = seen_until - one
    if sure > normal, do: sure, else: 0
  end

  # the first two different trains
  defp next_two([first | rest]) do
    [first | rest |> Enum.drop_while(&(&1 - first < @same_train)) |> Enum.take(1)]
  end

  # nothing is coming
  defp next_two([]), do: []
end
