# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# tracker.ex
# Follows each train from platform to platform, because the feed only says where trains will be next

defmodule Slowronto.Subway.Tracker do
  # a train this many seconds away is at the platform, the feed only counts whole minutes
  @here 20
  # a stop that leaves the feed this many seconds before its time was reached, not cancelled
  @due 60
  # nobody gets back to the same platform faster than this many seconds
  @round 900
  # places a train was at longer ago than this many seconds are forgotten
  @forget 3600
  # after this many seconds without news we missed too much and have to start over
  @lost 300

  # what we know before the first look
  def new, do: %{looked_at: nil, trains: %{}}

  # adds one new download, trips are the trains in the feed and now is when the feed was made
  # trains is a map from {line, vehicle} to a map from platform to {state, time, seen}
  # the state is :coming, :here or :gone, and the time is when it gets or got there
  # seen is the last time it was at the platform, which is about when it left, or nil before that
  def look(tracker, trips, now) do
    # start over if we missed too much, or if the time went backwards
    known =
      if tracker.looked_at && (now - tracker.looked_at) in 0..@lost, do: tracker.trains, else: %{}

    # the next stops of every train, by vehicle because trip ids change along the way
    coming =
      for %{line: line, vehicle_id: vehicle, stops: stops} when vehicle not in [nil, ""] <- trips,
          into: %{},
          do: {{line, vehicle}, Map.new(stops, &{&1.stop_id, &1.time})}

    # move every train forward, also the ones that are not in the feed any more
    trains =
      for train <- Enum.uniq(Map.keys(known) ++ Map.keys(coming)),
          places = follow(Map.get(known, train, %{}), Map.get(coming, train, %{}), now),
          # forget trains with nothing left
          places != %{},
          into: %{},
          do: {train, places}

    %{looked_at: now, trains: trains}
  end

  # moves one train forward, one platform at a time
  defp follow(known, coming, now) do
    for platform <- Enum.uniq(Map.keys(known) ++ Map.keys(coming)),
        place = step(known[platform], coming[platform], now),
        into: %{},
        do: {platform, place}
  end

  # the second part is the time in the feed, or nil when the platform is not in it
  # still at the platform, so keep the time it got there
  defp step({:here, since, _seen}, time, now) when time != nil, do: {:here, since, now}
  # it just left
  defp step({:here, since, seen}, nil, _now), do: {:gone, since, seen}
  # it left a while ago, returning nil forgets it
  defp step({:gone, since, seen}, nil, now),
    do: if(now - since <= @forget, do: {:gone, since, seen})

  # it left but is in the feed again
  defp step({:gone, since, _seen}, time, now) do
    # that is a hiccup if it is there right now, or else a new round
    if time <= now + @due and now - since < @round,
      do: {:here, since, now},
      else: step(nil, time, now)
  end

  # it was coming and is not in the feed any more, so it got there or it turned off
  defp step({:coming, time, nil}, nil, now),
    do: if(time <= now + @due, do: {:gone, min(time, now), min(time, now)})

  # it is there now
  defp step(_known, time, now) when time <= now + @here, do: {:here, min(time, now), now}
  # it is still on the way
  defp step(_known, time, _now), do: {:coming, time, nil}
end
