# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# importer.ex
# Turns a schedule zip into rows in our database, all at once or not at all

defmodule Slowronto.Schedule.Importer do
  # lets us write database questions in Elixir
  import Ecto.Query

  # shorter names for the modules we use
  alias Slowronto.Repo

  alias Slowronto.Schedule.{
    Day,
    FirstTrain,
    GtfsFile,
    Normal,
    Normals,
    ServiceDays,
    Stop,
    Version
  }

  # the subway and LRT lines
  @lines ~w(1 2 4 5 6)
  # how many rows to save in one go, SQLite has a limit
  @batch 500
  # how long to keep a schedule after its last day
  @keep_days 7

  # reads the zip and saves it as a new version
  # any problem crashes here before saving, so the old schedule stays in use
  def import_file(path, source_updated_at) do
    # read everything first, this is the slow part and it does not touch the database
    schedule = GtfsFile.open(path, &read/1)

    # save it all in one step so nobody can ever see half of it
    {:ok, version} = Repo.transaction(fn -> save(schedule, source_updated_at) end)
    # hand back the new version
    version
  end

  # reads the parts we need out of the zip
  defp read(zip) do
    # the trips on our lines
    trips = read_trips(zip)
    # every stop those trips make
    visits = read_visits(zip, trips)
    # the services our trips use
    used = MapSet.new(trips, fn {_trip, {_line, service}} -> service end)
    # the weekly pattern
    calendar = zip |> GtfsFile.rows("calendar.txt") |> Enum.to_list()
    # the special dates
    exceptions = zip |> GtfsFile.rows("calendar_dates.txt") |> Enum.to_list()
    # which services run on each date
    days = ServiceDays.build(calendar, exceptions, used)
    # rides between neighbouring platforms
    rides = Normals.rides(visits, trips)

    # a schedule with no trains must never replace a good one
    if rides == [] or days == %{}, do: raise("the schedule has no subway trains in it")

    # hand back everything we want to save
    %{
      days: days,
      normals: for_each_kind(days, &Normals.for_services(rides, &1)),
      first_trains: for_each_kind(days, &Normals.first_trains(visits, trips, &1)),
      stops: read_stops(zip, visits)
    }
  end

  # makes a map from trip id to its line and service
  defp read_trips(zip) do
    for row <- GtfsFile.rows(zip, "trips.txt"), row["route_id"] in @lines, into: %{} do
      # copy the text so we do not keep the whole file piece it came from
      {copy(row["trip_id"]), {copy(row["route_id"]), copy(row["service_id"])}}
    end
  end

  # makes a list of every stop our trips make
  defp read_visits(zip, trips) do
    # the ids of our trips
    ids = trips |> Map.keys() |> MapSet.new()

    # go through the huge file but only read our trips
    for row <- GtfsFile.rows(zip, "stop_times.txt", only: {"trip_id", ids}) do
      # keep the trip, the order, the platform and the time
      {copy(row["trip_id"]), String.to_integer(row["stop_sequence"]), copy(row["stop_id"]),
       seconds(row["arrival_time"])}
    end
  end

  # makes the rows for each kind of day, make gets the services of that day
  defp for_each_kind(days, make) do
    for services <- days |> Map.values() |> Enum.uniq(),
        row <- make.(services) do
      # remember which kind of day it is for
      Map.put(row, :day_type, ServiceDays.day_type(services))
    end
  end

  # reads the platforms our trains use and the stations they belong to
  defp read_stops(zip, visits) do
    # the platforms our trains stop at
    used = MapSet.new(visits, fn {_trip, _order, stop, _time} -> stop end)
    # every stop in the file by its id
    stops = Map.new(GtfsFile.rows(zip, "stops.txt"), &{&1["stop_id"], &1})
    # the stations those platforms belong to
    parents = for id <- used, parent = stops[id]["parent_station"], parent != "", do: parent

    # go through platforms and stations together
    for id <- Enum.uniq(Enum.to_list(used) ++ parents) do
      # a missing stop means the file is damaged, so crash here
      row = Map.fetch!(stops, id)

      # keep only what we need
      %{
        # the TTC id
        stop_id: id,
        # the name people see
        name: row["stop_name"],
        # the place on the map
        lat: number(row["stop_lat"]),
        lon: number(row["stop_lon"]),
        # an empty station means it has none
        parent_id: if(row["parent_station"] != "", do: row["parent_station"])
      }
    end
  end

  # puts everything in the database
  defp save(schedule, source_updated_at) do
    # the first and last dates it covers
    {first, last} = schedule.days |> Map.keys() |> Enum.min_max(Date)

    # save the version first so the other rows can point to it
    version =
      Repo.insert!(%Version{
        source_updated_at: source_updated_at,
        starts_on: first,
        ends_on: last
      })

    # one row for each date
    days =
      for {date, services} <- schedule.days,
          do: %{date: date, day_type: ServiceDays.day_type(services)}

    # save the four lists
    insert_all(Day, days, version)
    insert_all(Stop, schedule.stops, version)
    insert_all(Normal, schedule.normals, version)
    insert_all(FirstTrain, schedule.first_trains, version)

    # the last day we still care about
    cutoff = Date.add(Date.utc_today(), -@keep_days)
    # delete schedules that ended before then, their rows go with them
    Repo.delete_all(from v in Version, where: v.ends_on < ^cutoff and v.id != ^version.id)
    # hand back the new version
    version
  end

  # saves a long list in smaller groups
  defp insert_all(table, rows, version) do
    rows
    # mark every row with its version
    |> Stream.map(&Map.put(&1, :version_id, version.id))
    # cut the list into groups
    |> Stream.chunk_every(@batch)
    # save each group
    |> Enum.each(&Repo.insert_all(table, &1))
  end

  # turns a time like "25:10:00" into seconds
  defp seconds(text) do
    # split it and read each part, some files put a space before the hour
    [hours, minutes, seconds] =
      text |> String.trim() |> String.split(":") |> Enum.map(&String.to_integer/1)

    # add them up, hours can be past 24
    hours * 3600 + minutes * 60 + seconds
  end

  # reads a number like "43.7" or "43"
  defp number(text) do
    # the whole text has to be a number
    {value, ""} = Float.parse(text)
    # hand it back
    value
  end

  # makes a separate copy of a small piece of text
  defp copy(text), do: :binary.copy(text)
end
