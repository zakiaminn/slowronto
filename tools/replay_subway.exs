# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# replay_subway.exs
# Plays a recording through the real delay code and lists every slow part it finds, next to the alerts from that time
# It never asks the TTC for anything. Run it in server/, times at the end are optional:
# mix run --no-start ../tools/replay_subway.exs ../recordings/<folder> 07:00 08:00

defmodule ReplaySubway do
  # the same modules the site uses
  alias Slowronto.Feeds.Decoder
  alias Slowronto.Schedule
  alias Slowronto.Subway.{Delays, History, Trips}

  # the time zone of the file names
  @zone "America/Toronto"
  # two slow parts closer than this many seconds are one event
  @apart 300

  # reads everything and prints the report
  def run([folder | times]) do
    [from, to] = if length(times) == 2, do: times, else: ["00:00", "24:00"]
    # every look at the trains, with the delays found in it
    alerts = downloads(folder, "subway_alerts", :alerts)
    looks = folder |> downloads("subway_trips", :trips) |> play(alerts)
    # only print the part we asked for, everything before it is still needed to measure
    looks = Enum.filter(looks, &(clock(&1.at) >= from and clock(&1.at) < to))

    print_lines(looks)
    looks |> events() |> print_events(alerts)
    print_alerts(alerts)
  end

  # reads all files of one feed, but not the newest one because it can be half written
  defp downloads(folder, feed, kind) do
    for file <-
          folder
          |> Path.join("#{feed}/*.pb.gz")
          |> Path.wildcard()
          |> Enum.sort()
          |> Enum.drop(-1),
        now = saved_at(Path.basename(file, ".pb.gz")),
        # bad files are skipped like on the site
        {:ok, items, made_at} <- [
          Decoder.decode(kind, file |> File.read!() |> :zlib.gunzip(), now)
        ],
        do: {made_at, items}
  end

  # turns a file name like 20261223-061732 into a time
  defp saved_at(
         <<y::binary-4, m::binary-2, d::binary-2, "-", h::binary-2, min::binary-2, s::binary-2>>
       ) do
    {:ok, time} = NaiveDateTime.from_iso8601("#{y}-#{m}-#{d}T#{h}:#{min}:#{s}")
    time |> DateTime.from_naive!(@zone) |> DateTime.to_unix()
  end

  # does what subway.ex does for every download
  defp play(downloads, alerts) do
    {looks, _history} =
      for {at, trips} <- downloads, trips != [], reduce: {[], History.new()} do
        {looks, history} ->
          directions = directions(at)
          history = History.add(history, directions, trips, at)
          measured = History.trips(history, directions)
          names = Process.get({:names, :all})
          delays = Delays.find(directions, measured, alerts_at(alerts, at), names)

          look = %{
            at: at,
            measured: measured,
            delays: delays,
            slowness: Delays.line_slowness(directions, delays)
          }

          {[look | looks], history}
      end

    Enum.reverse(looks)
  end

  # the alerts from the last download before a time
  defp alerts_at(alerts, at) do
    alerts
    |> Enum.take_while(fn {made_at, _} -> made_at <= at end)
    |> List.last({at, []})
    |> elem(1)
  end

  # what is normal at this hour, remembered because the database is asked once an hour
  defp directions(at) do
    hour = Schedule.service_time(DateTime.from_unix!(at))

    with nil <- Process.get(hour) do
      {:ok, normal} = Schedule.normal_now(DateTime.from_unix!(at))
      Process.put({:names, :all}, normal.names)
      directions = Trips.directions(normal.times, normal.first_trains, normal.reached)
      Process.put(hour, directions)
      directions
    end
  end

  # one row for each line
  defp print_lines(looks) do
    IO.puts(
      "#{length(looks)} looks from #{clock(hd(looks).at)} to #{clock(List.last(looks).at)}\n"
    )

    IO.puts(
      "line  measured  worst trip in minutes over normal  looks with a slow part  slowest line"
    )

    IO.puts("                middle   9 of 10      most")

    for line <- looks |> Enum.flat_map(&Map.keys(&1.slowness)) |> Enum.uniq() |> Enum.sort() do
      # the trips that can show a delay
      trips =
        for look <- looks,
            do: Enum.filter(look.measured, &(&1.direction.line == line and &1.long?))

      seen = for list <- trips, trip <- list, do: if(trip.extra, do: 1, else: 0)

      worst =
        for list <- trips,
            extras = for(%{extra: e} when e != nil <- list, do: e),
            extras != [],
            do: Enum.max(extras) / 60

      slow =
        Enum.count(looks, fn look -> Enum.any?(look.delays, &(&1.direction.line == line)) end)

      slowness = looks |> Enum.map(&(&1.slowness[line] || 1)) |> Enum.max()

      IO.puts(
        String.pad_trailing(line, 6) <>
          String.pad_leading("#{percent(Enum.sum(seen), length(seen))}", 8) <>
          Enum.map_join([0.5, 0.9, 1], &String.pad_leading(at(worst, &1), 10)) <>
          String.pad_leading("#{slow} (#{percent(slow, length(looks))})", 24) <>
          String.pad_leading("#{Float.round(slowness / 1, 2)}", 14)
      )
    end
  end

  # puts slow parts that follow each other on the same line and in the same direction together
  defp events(looks) do
    for(look <- looks, delay <- look.delays, do: {look.at, delay})
    |> Enum.group_by(fn {_at, delay} ->
      # slow and no service are never one event, even when one comes right after the other
      {delay.direction.line, elem(delay.direction.platforms, 0), delay.kind}
    end)
    |> Enum.flat_map(fn {_direction, found} ->
      Enum.chunk_while(
        found,
        [],
        fn
          one, [] ->
            {:cont, [one]}

          {at, _} = one, [{last, _} | _] = group when at - last <= @apart ->
            {:cont, [one | group]}

          one, group ->
            {:cont, group, [one]}
        end,
        &{:cont, &1, []}
      )
    end)
    |> Enum.map(fn group ->
      %{found: group, from: group |> List.last() |> elem(0), to: group |> hd() |> elem(0)}
    end)
    |> Enum.sort_by(& &1.from)
  end

  # one row for each event, with what the TTC said about that line at that time
  defp print_events(events, alerts) do
    IO.puts("\n#{length(events)} parts that were slow or had no service")

    for %{found: found, from: from, to: to} <- events do
      {_at, worst} = Enum.max_by(found, fn {_at, delay} -> delay.extra end)
      # nobody knows how long a ride takes without trains
      lost =
        if worst.kind == :slow,
          do: "up to +#{Float.round(worst.extra / 60, 1)} min",
          else: "no service"

      line = worst.direction.line

      ids =
        for {at, list} <- alerts,
            at in (from - 600)..(to + 600),
            a <- list,
            line in a.lines,
            uniq: true,
            do: a.id

      alert = if ids == [], do: "no alert", else: "alert #{Enum.join(ids, ", ")}"

      IO.puts(
        "#{clock(from)} to #{clock(to)}  Line #{line}  #{name(worst, worst.from)} to #{name(worst, worst.to)}  " <>
          "#{lost}  #{alert}"
      )
    end
  end

  # every alert in the recording once
  defp print_alerts(alerts) do
    IO.puts("\nalerts")

    for {_id, seen} <-
          alerts
          |> Enum.flat_map(fn {at, list} -> Enum.map(list, &{at, &1}) end)
          |> Enum.group_by(fn {_, a} -> a.id end) do
      {first, alert} = hd(seen)
      {last, _} = List.last(seen)
      lines = Enum.join(alert.lines, ", ")

      IO.puts(
        "#{clock(first)} to #{clock(last)}  #{alert.id}  Line #{lines}  #{alert.effect}  #{String.slice(alert.text, 0, 90)}"
      )
    end
  end

  # the station at a place on a line
  defp name(delay, place), do: Process.get({:names, :all})[elem(delay.direction.platforms, place)]
  # a time like 07:12
  defp clock(at),
    do: at |> DateTime.from_unix!() |> DateTime.shift_zone!(@zone) |> Calendar.strftime("%H:%M")

  # a whole percent
  defp percent(_part, 0), do: "0%"
  defp percent(part, all), do: "#{round(100 * part / all)}%"
  # the value at a place in the sorted list
  defp at([], _share), do: "-"

  defp at(list, share),
    do: "#{list |> Enum.sort() |> Enum.at(ceil(share * length(list)) - 1) |> Float.round(1)}"
end

# only the database and what it needs, so nothing asks the TTC for data
{:ok, _} = Application.ensure_all_started([:ecto_sqlite3, :tz, :protobuf])
{:ok, _} = Slowronto.Repo.start_link(log: false)
Logger.configure(level: :warning)
ReplaySubway.run(System.argv())
