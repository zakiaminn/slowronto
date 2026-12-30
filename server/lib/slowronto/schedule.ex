# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# schedule.ex
# Answers questions about what is normal right now, the rest of the server only talks to this file

defmodule Slowronto.Schedule do
  # lets us write database questions in Elixir
  import Ecto.Query

  # shorter names for the modules we use
  alias Slowronto.Repo
  alias Slowronto.Schedule.{CityMap, Day, FirstTrain, Normal, Stop, Version}

  # the time zone for everything in this project
  @time_zone "America/Toronto"
  # trains before this time belong to the night before
  # the latest train we saw is 4:22 on New Year's and the earliest is 4:55
  @day_starts ~T[04:30:00]

  # says if we already have the file from this time
  def imported?(source_updated_at) do
    # look for a version with the same time
    Repo.exists?(from v in Version, where: v.source_updated_at == ^source_updated_at)
  end

  # finds the schedule to use on a date, or nil if we have none
  def version_for(date) do
    # the newest one that has trains on this exact date
    # a schedule for next month waits its turn, even if one stray date is in it
    covers =
      from v in Version,
        join: d in Day,
        on: d.version_id == v.id and d.date == ^date,
        order_by: [desc: v.id],
        limit: 1

    # if none has it, use the one that ended last
    Repo.one(covers) ||
      Repo.one(from v in Version, order_by: [desc: v.ends_on, desc: v.id], limit: 1)
  end

  # gives back what is normal at this moment, times is a map from {line, from platform, to platform}
  # to its ride and gap in seconds, and an empty map means no trains are planned this hour
  def normal_now(now \\ DateTime.utc_now()) do
    # the service day and hour, which are not always the calendar ones
    {date, hour} = service_time(now)

    # find the right schedule
    case version_for(date) do
      # we never imported one
      nil ->
        {:error, :no_schedule}

      # we have one
      version ->
        # the kind of day it is, and if we had to guess
        {day_type, guessed?} = day_type(version, date)
        # every line, and the station of each platform
        %{lines: lines, names: names, reached: reached} = fixed_parts(version)

        # hand back the answer
        {:ok,
         %{
           # which schedule it came from
           schedule: version.id,
           # true when no schedule has this date and we are guessing
           out_of_date: guessed?,
           lines: lines,
           names: names,
           # the platforms trains come to from another one at any time, so not the real ends of a line
           reached: reached,
           times: times(version, day_type, hour),
           # when the first train of the day is planned at each platform
           first_trains: first_trains(version, day_type, day_start(date))
         }}
    end
  end

  # the normal ride and gap for each pair in one hour
  defp times(version, day_type, hour) do
    query =
      from n in Normal,
        where: n.version_id == ^version.id and n.day_type == ^day_type and n.hour == ^hour

    # put each pair beside its numbers
    for row <- Repo.all(query), into: %{} do
      {{row.line, row.from_stop, row.to_stop},
       %{ride_seconds: row.ride_seconds, gap_seconds: row.gap_seconds}}
    end
  end

  # a map from {line, platform} to the time of the first planned train, in seconds like the feeds use
  defp first_trains(version, day_type, day_start) do
    query =
      from f in FirstTrain, where: f.version_id == ^version.id and f.day_type == ^day_type

    for row <- Repo.all(query),
        into: %{},
        do: {{row.line, row.stop_id}, DateTime.to_unix(day_start) + row.seconds}
  end

  # gives back every platform and station in a schedule
  def stops(version_id), do: Repo.all(from s in Stop, where: s.version_id == ^version_id)

  # gives back the stations and tracks to draw for this moment
  def city_map(now \\ DateTime.utc_now()) do
    # the service day we are in
    {date, _hour} = service_time(now)

    # find the right schedule
    case version_for(date) do
      # we never imported one
      nil -> {:error, :no_schedule}
      # we have one
      version -> {:ok, fixed_parts(version).map}
    end
  end

  # gives back the map we used last, or nil when there is none yet
  # this never asks the database, so it is always fast and also works while a new schedule is being imported
  def last_map do
    case :persistent_term.get(__MODULE__, nil) do
      {_version, parts} -> parts.map
      nil -> nil
    end
  end

  # the lines, the station names and the map never change inside one schedule, and finding them is slow
  # so they are made once and kept in a place that every process can read without making a copy
  defp fixed_parts(version) do
    case :persistent_term.get(__MODULE__, nil) do
      # we already made them for this schedule
      {^version, parts} ->
        parts

      # we have none, or they are from another schedule
      _ ->
        parts = make_fixed_parts(version)
        :persistent_term.put(__MODULE__, {version, parts})
        parts
    end
  end

  # reads the whole schedule once and makes the parts that never change
  defp make_fixed_parts(version) do
    # every pair of neighbouring platforms, on any day and at any hour
    pairs =
      Repo.all(
        from n in Normal,
          where: n.version_id == ^version.id,
          distinct: true,
          select: {n.line, n.from_stop, n.to_stop}
      )

    stops = stops(version.id)

    %{
      # every line, in order
      lines: pairs |> Enum.map(fn {line, _from, _to} -> line end) |> Enum.uniq() |> Enum.sort(),
      # the station of each platform
      names: CityMap.station_names(stops),
      # every {line, platform} that trains come to from another one
      reached: MapSet.new(pairs, fn {line, _from, to} -> {line, to} end),
      # the map, with a number so browsers can see when there is a new one
      map: stops |> CityMap.build(pairs) |> Map.put(:schedule, version.id)
    }
  end

  # turns a moment into a service day and an hour, 1 a.m. on Friday is hour 25 of Thursday
  def service_time(now) do
    # use Toronto time
    local = DateTime.shift_zone!(now, @time_zone)
    # today's date
    today = DateTime.to_date(local)
    # early morning still belongs to yesterday
    early? = Time.compare(DateTime.to_time(local), @day_starts) == :lt
    # pick the service day
    date = if early?, do: Date.add(today, -1), else: today
    # count the full hours since that day started
    {date, div(DateTime.diff(local, day_start(date)), 3600)}
  end

  # schedules count from 12 hours before noon, which stays right when the clocks change
  defp day_start(date),
    do: date |> DateTime.new!(~T[12:00:00], @time_zone) |> DateTime.add(-12, :hour)

  # finds the kind of day for a date, and says if it is a guess
  defp day_type(version, date) do
    # every date in the schedule and its kind
    days = Repo.all(from d in Day, where: d.version_id == ^version.id, order_by: [desc: d.date])

    # look for the date itself
    case Enum.find(days, &(&1.date == date)) do
      # it is not in the schedule, so use the usual kind for that part of the week
      nil -> {usual_day_type(days, date), true}
      # it is there
      day -> {day.day_type, false}
    end
  end

  # finds the most common kind of day, so one holiday does not decide for every Friday
  defp usual_day_type(days, date) do
    # dates from the same part of the week, newest first
    alike = for day <- days, week_part(day.date) == week_part(date), do: day.day_type
    # count each kind
    counts = Enum.frequencies(alike)
    # take the most common one, and the newest one when there is a tie
    Enum.max_by(alike, &counts[&1], fn -> nil end) || hd(days).day_type
  end

  # splits the week into weekdays, Saturday and Sunday
  defp week_part(date) do
    # Monday is 1 and Sunday is 7
    case Date.day_of_week(date) do
      # Saturday has its own service
      6 -> :saturday
      # so does Sunday
      7 -> :sunday
      # the rest are the same
      _ -> :weekday
    end
  end
end
