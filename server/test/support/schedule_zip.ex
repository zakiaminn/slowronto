# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# schedule_zip.ex
# Makes tiny schedule zips for the tests, so they never need the real one

defmodule Slowronto.ScheduleZip do
  # makes a zip with one line, three platforms and a train every few minutes
  # options change the dates, the ride time, the gap and any whole file
  def make(opts \\ []) do
    # the first and last day
    first = Keyword.get(opts, :first, "20261220")
    last = Keyword.get(opts, :last, "20270102")
    # seconds between platforms and between trains
    ride = Keyword.get(opts, :ride, 120)
    gap = Keyword.get(opts, :gap, 300)

    # the files a schedule has
    files = %{
      # weekday, Saturday, Sunday and holiday services
      "calendar.txt" => """
      service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
      1,1,1,1,1,1,0,0,#{first},#{last}
      2,0,0,0,0,0,1,0,#{first},#{last}
      3,0,0,0,0,0,0,1,#{first},#{last}
      7,0,0,0,0,0,0,0,#{first},#{last}
      99,1,1,1,1,1,1,1,#{first},#{last}
      """,
      # the special dates
      "calendar_dates.txt" => special_dates(first, last),
      # three platforms, two stations and a bus stop we do not want
      "stops.txt" => """
      stop_id,stop_name,stop_lat,stop_lon,parent_station
      A,"First Station, Southbound",43.70,-79.40,PA
      B,Second Station - Southbound,43.69,-79.39,PB
      C,Third Station - Southbound,43.68,-79.38,
      PA,First Station,43.70,-79.40,
      PB,Second Station,43.69,-79.39,
      BUS,Some Bus Stop,43.60,-79.30,
      """,
      # the trains, and one bus we do not want
      "trips.txt" => trips(),
      # when the trains stop
      "stop_times.txt" => stop_times(ride, gap)
    }

    # let the test replace any of the files
    files = Map.merge(files, Keyword.get(opts, :files, %{}))
    # a new name each time so tests never share a zip, also when two test runs go at the same time
    path =
      Path.join(
        System.tmp_dir!(),
        "slowronto-test-#{System.pid()}-#{System.unique_integer([:positive])}.zip"
      )

    # the zip tool wants its own kind of text
    entries = for {name, text} <- files, do: {String.to_charlist(name), text}
    # write the zip
    {:ok, _} = :zip.create(String.to_charlist(path), entries)
    # delete it when the test ends
    ExUnit.Callbacks.on_exit(fn -> File.rm(path) end)
    # hand back where it is
    path
  end

  # Christmas swaps weekday service for holiday service, if the schedule covers it
  defp special_dates(first, last) do
    # dates written like this can be compared as text
    christmas = if first <= "20261225" and last >= "20261225", do: "7,20261225,1\n1,20261225,2\n"
    # put the names on top
    "service_id,date,exception_type\n#{christmas}"
  end

  # weekday trains run at 8 a.m. and late at night, the other days only at 8 a.m.
  defp plan, do: [{"1", 8}, {"1", 25}, {"2", 8}, {"3", 8}, {"7", 8}]

  # twelve trains for each part of the plan, and a bus
  defp trips do
    # one line for each train
    rows =
      for {service, hour} <- plan(),
          number <- 0..11,
          do: "1,#{service},t#{service}-#{hour}-#{number}\n"

    # put the names on top and the bus at the end
    Enum.join(["route_id,service_id,trip_id\n" | rows] ++ ["501,99,bus-1\n"])
  end

  # three stops for each train
  defp stop_times(ride, gap) do
    # go through every train and platform
    rows =
      for {service, hour} <- plan(),
          number <- 0..11,
          {stop, order} <- [{"A", 1}, {"B", 2}, {"C", 3}] do
        # the time it stops there
        time = clock(hour * 3600 + number * gap + (order - 1) * ride)
        # the line for the file
        "t#{service}-#{hour}-#{number},#{time},#{time},#{stop},#{order}\n"
      end

    # put the names on top and the bus at the end
    Enum.join(
      ["trip_id,arrival_time,departure_time,stop_id,stop_sequence\n" | rows] ++
        ["bus-1,08:00:00,08:00:00,BUS,1\n"]
    )
  end

  # writes seconds the way schedules do, like 25:10:00
  defp clock(seconds) do
    # split it into hours, minutes and seconds
    [div(seconds, 3600), div(rem(seconds, 3600), 60), rem(seconds, 60)]
    # always use two digits
    |> Enum.map_join(":", &String.pad_leading("#{&1}", 2, "0"))
  end
end
