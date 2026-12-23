# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# made_up_line.ex
# A made-up line with trains on it, sent in the real feed format, to test delays we never recorded

defmodule Slowronto.MadeUpLine do
  # the parts of the feed format we need
  import Slowronto.FeedData, only: [feed: 2, train: 3]
  # reads the feed like the server does, and has the database
  alias Slowronto.Feeds.Decoder
  alias Slowronto.Repo
  # the tables of a schedule
  alias Slowronto.Schedule.{Day, Normal, Stop, Version}
  # puts the downloads together like the server does
  alias Slowronto.Subway.{History, Trips}

  # the line has platforms P0 to P12, two minutes apart, with a train every 4 minutes
  @last 12
  @ride 120
  @gap 240
  # trains stay this many seconds behind the one in front
  @behind 90
  # the feed looks this many seconds ahead
  @ahead 600
  # when the first train of the day leaves P0
  @start 1_798_000_000

  # what the schedule says is normal, in the same shape as Schedule.normal_now
  def times do
    for place <- 0..(@last - 1),
        into: %{},
        do: {{"1", "P#{place}", "P#{place + 1}"}, %{ride_seconds: @ride, gap_seconds: @gap}}
  end

  # the directions made from those times
  def directions, do: Trips.directions(times())

  # puts the line in the database with the same times at every hour, so tests work at any time of day
  def save_schedule do
    %{id: id} =
      Repo.insert!(%Version{
        source_updated_at: "made up",
        starts_on: ~D[2026-12-20],
        ends_on: ~D[2027-01-02]
      })

    # one kind of day is enough, other dates use it too
    Repo.insert!(%Day{version_id: id, date: ~D[2026-12-23], day_type: "1"})

    for place <- 0..@last do
      name = "Station #{place} Station - Platform"
      Repo.insert!(%Stop{version_id: id, stop_id: "P#{place}", name: name, lat: 43.7, lon: -79.4})
    end

    rows =
      for hour <- 0..30, {{line, from, to}, normal} <- times() do
        Map.merge(normal, %{
          version_id: id,
          day_type: "1",
          hour: hour,
          line: line,
          from_stop: from,
          to_stop: to
        })
      end

    # the table wants numbers with a decimal point
    rows = for row <- rows, do: %{row | ride_seconds: @ride / 1, gap_seconds: @gap / 1}
    Repo.insert_all(Normal, rows)
  end

  # a moment this many minutes after the first train, start can say when that one left
  def at(minutes, start \\ @start), do: start + round(minutes * 60)

  # runs the line and adds a download every 30 seconds, and gives back the history at the end
  # changes can have :start, :hold, :slow and :missing, see run/1
  # :edit changes the trips of a download, and :directions measures only a part of the line
  def history(minutes, changes \\ []) do
    # what every train does all day
    trains = run(changes)
    edit = Keyword.get(changes, :edit, fn trips, _minute -> trips end)
    start = Keyword.get(changes, :start, @start)
    directions = Keyword.get(changes, :directions, directions())

    for minute <- halves(minutes), reduce: History.new() do
      history ->
        # make the bytes and read them back
        now = at(minute, start)
        {:ok, trips, made_at} = Decoder.decode(:trips, download(trains, now), now)
        # the feeds process never passes on an empty list
        case edit.(trips, minute) do
          [] -> history
          trips -> History.add(history, directions, trips, made_at)
        end
    end
  end

  # one download in the real format, for trains from run/1
  def download(trains, now) do
    for(
      {vehicle, arrivals} <- trains,
      stops = ahead(arrivals, now),
      stops != [],
      do: {vehicle, stops}
    )
    |> Enum.map(fn {vehicle, stops} -> train("trip #{vehicle}", stops, vehicle: "#{vehicle}") end)
    |> feed(now)
  end

  # when each train really gets to each platform, as a map from train number to a list of times
  # start: when the first train leaves
  # hold: {place, from, to} stops everyone at a platform between two minutes
  # slow: {first, last, seconds} adds seconds to every ride between two platforms
  # missing: a list of train numbers that never left
  def run(changes \\ []) do
    missing = Keyword.get(changes, :missing, [])
    start = Keyword.get(changes, :start, @start)

    # one train after the other, because each one has to stay behind the last one
    {trains, _last} =
      for number <- 0..40, number not in missing, reduce: {%{}, nil} do
        {trains, in_front} ->
          arrivals = drive(start + number * @gap, in_front, changes)
          {Map.put(trains, number, arrivals), arrivals}
      end

    trains
  end

  # drives one train to the end of the line
  defp drive(leaves, in_front, changes) do
    {hold_at, hold_from, hold_to} = Keyword.get(changes, :hold, {nil, 0, 0})
    start = Keyword.get(changes, :start, @start)
    {slow_from, slow_to, extra} = Keyword.get(changes, :slow, {0, 0, 0})

    Enum.reduce(1..@last, [leaves], fn place, [before | _] = arrivals ->
      # the normal ride, or a slow one
      ride = if place in (slow_from + 1)..slow_to//1, do: @ride + extra, else: @ride
      # stay behind the train in front, and wait until it left the platform
      time = Enum.max([before + ride | free(in_front, place)])
      # nobody leaves the platform with the hold before it is over
      held? = place - 1 == hold_at and time in at(hold_from, start)..at(hold_to, start)
      [if(held?, do: at(hold_to, start) + ride, else: time) | arrivals]
    end)
    |> Enum.reverse()
  end

  # the times when a platform is free again
  defp free(nil, _place), do: []

  defp free(in_front, place) do
    behind = Enum.at(in_front, place) + @behind
    if place < @last, do: [behind, Enum.at(in_front, place + 1) - @ride + 30], else: [behind]
  end

  # what the feed says about one train, in whole minutes like the real one
  defp ahead(arrivals, now) do
    # how many platforms it has been to
    been = Enum.count(arrivals, &(&1 <= now))

    cond do
      # it did not start yet, or it is done
      been == 0 or been > @last ->
        []

      true ->
        # the feed thinks the rest of the ride is normal, so a held train always looks fine
        next = max(Enum.at(arrivals, been) - now, 0)
        waiting? = next > @ride
        next = min(next, @ride)
        # the first 20 seconds at a platform it is still there, and also while it is held
        here? = waiting? or now - Enum.at(arrivals, been - 1) < 20
        stops = for place <- been..@last, do: {place, next + (place - been) * @ride}

        for {place, wait} <- if(here?, do: [{been - 1, 0} | stops], else: stops),
            wait <= @ahead,
            do: {"P#{place}", now + 60 * div(wait + 30, 60)}
    end
  end

  # every half minute up to this one
  defp halves(minutes), do: for(half <- 0..round(minutes * 2), do: half / 2)
end
