# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# schedule_test.exs
# Checks importing a schedule and asking what is normal

defmodule Slowronto.ScheduleTest do
  # use the shared database setup
  use Slowronto.DataCase

  # shorter names for the modules we use
  alias Slowronto.{Schedule, ScheduleZip}
  alias Slowronto.Schedule.{Importer, Version}

  # makes a Toronto time from text without a zone
  defp toronto(text) do
    # read it and put it in our time zone
    text |> NaiveDateTime.from_iso8601!() |> DateTime.from_naive!("America/Toronto")
  end

  test "gives the normal ride and gap for the hour" do
    # one schedule with a 2 minute ride and a train every 5 minutes
    Importer.import_file(ScheduleZip.make(), "v1")
    # ask on a normal Wednesday morning
    {:ok, normal} = Schedule.normal_now(toronto("2026-12-23T08:15:00"))

    # it is still in date
    refute normal.out_of_date
    # both pairs are there and the bus is not
    assert normal.times == %{
             {"1", "A", "B"} => %{ride_seconds: 120.0, gap_seconds: 300.0},
             {"1", "B", "C"} => %{ride_seconds: 120.0, gap_seconds: 300.0}
           }
  end

  test "knows when the first train of the day is planned at each platform" do
    Importer.import_file(ScheduleZip.make(), "v1")

    # the first one leaves at 8:00 and takes 2 minutes to each platform, and A, B and C are in a row
    first = fn clock -> DateTime.to_unix(toronto("2026-12-23T" <> clock)) end

    expected = %{
      {"1", "A"} => first.("08:00:00"),
      {"1", "B"} => first.("08:02:00"),
      {"1", "C"} => first.("08:04:00")
    }

    # it is the same all day
    for now <- ["2026-12-23T06:15:00", "2026-12-23T08:15:00", "2026-12-24T01:15:00"] do
      {:ok, normal} = Schedule.normal_now(toronto(now))
      assert normal.first_trains == expected
    end
  end

  test "knows which platforms are not the start of a line at any hour" do
    Importer.import_file(ScheduleZip.make(), "v1")
    # trains go from A to B to C, so nobody comes to A, also not at an hour without trains
    for now <- ["2026-12-23T08:15:00", "2026-12-23T06:15:00"] do
      {:ok, normal} = Schedule.normal_now(toronto(now))
      assert normal.reached == MapSet.new([{"1", "B"}, {"1", "C"}])
    end
  end

  test "saves platforms and their stations but not bus stops" do
    # import it
    version = Importer.import_file(ScheduleZip.make(), "v1")
    # look at the saved ids
    stops = Map.new(Schedule.stops(version.id), &{&1.stop_id, &1})

    # three platforms and two stations
    assert stops |> Map.keys() |> Enum.sort() == ~w(A B C PA PB)
    # the platform knows its station and its full name
    assert %{parent_id: "PA", name: "First Station, Southbound", lat: 43.7} = stops["A"]
    # a platform with no station has nothing there
    assert stops["C"].parent_id == nil
  end

  test "1 a.m. belongs to the day before" do
    # weekday trains also run in hour 25
    Importer.import_file(ScheduleZip.make(), "v1")

    # Thursday at 1:15 a.m. is still Wednesday service
    assert Schedule.service_time(toronto("2026-12-24T01:15:00")) == {~D[2026-12-23], 25}
    # so there are trains
    assert {:ok, %{times: times}} = Schedule.normal_now(toronto("2026-12-24T01:15:00"))
    assert map_size(times) == 2

    # Sunday at 1:15 a.m. is Saturday service, which has no late trains here
    assert {:ok, %{times: none}} = Schedule.normal_now(toronto("2026-12-27T01:15:00"))
    assert none == %{}
  end

  test "the service day changes at 4:30 a.m." do
    # just before is still yesterday
    assert Schedule.service_time(toronto("2027-01-01T04:29:00")) == {~D[2026-12-31], 28}
    # just after is today
    assert Schedule.service_time(toronto("2027-01-01T04:30:00")) == {~D[2027-01-01], 4}
  end

  test "hours stay right on the days the clocks change" do
    # the clocks jump ahead at 2 a.m. on March 14, 2027, and 8 a.m. is still hour 8
    assert Schedule.service_time(toronto("2027-03-14T08:00:00")) == {~D[2027-03-14], 8}
    # they go back at 2 a.m. on November 7, 2027, and 8 a.m. is still hour 8
    assert Schedule.service_time(toronto("2027-11-07T08:00:00")) == {~D[2027-11-07], 8}
  end

  test "a schedule for later waits until it starts" do
    # the one we use now, with a 2 minute ride
    Importer.import_file(ScheduleZip.make(), "v1")
    # a newer file that starts on January 3, with a 3 minute ride
    Importer.import_file(ScheduleZip.make(first: "20270103", last: "20270213", ride: 180), "v2")

    # today still uses the old one
    {:ok, today} = Schedule.normal_now(toronto("2026-12-23T08:15:00"))
    assert today.times[{"1", "A", "B"}].ride_seconds == 120.0

    # the first Monday after it starts uses the new one
    {:ok, later} = Schedule.normal_now(toronto("2027-01-04T08:15:00"))
    assert later.times[{"1", "A", "B"}].ride_seconds == 180.0
  end

  test "a stray date in a newer file does not take over the other days" do
    # the one we use now, with a 2 minute ride
    Importer.import_file(ScheduleZip.make(), "v1")
    # a file for January that also mentions an old holiday, with a 3 minute ride
    stray = "service_id,date,exception_type\n7,20261221,1\n"
    files = %{"calendar_dates.txt" => stray}

    Importer.import_file(
      ScheduleZip.make(first: "20270103", last: "20270213", ride: 180, files: files),
      "v2"
    )

    # December 23 is between the two, but it must still use the first one
    {:ok, normal} = Schedule.normal_now(toronto("2026-12-23T08:15:00"))
    assert normal.times[{"1", "A", "B"}].ride_seconds == 120.0
    refute normal.out_of_date
  end

  test "holidays use their own trains" do
    # weekday service has late trains in hour 25 and holiday service does not
    Importer.import_file(ScheduleZip.make(), "v1")
    # 1:15 a.m. after a normal Thursday has trains
    {:ok, thursday} = Schedule.normal_now(toronto("2026-12-25T01:15:00"))
    assert map_size(thursday.times) == 2
    # 1:15 a.m. after Christmas, which is a Friday, has none
    {:ok, christmas} = Schedule.normal_now(toronto("2026-12-26T01:15:00"))
    assert christmas.times == %{}
  end

  test "an old schedule still answers but says it is out of date" do
    # it ends on January 2
    Importer.import_file(ScheduleZip.make(), "v1")
    # ask on Friday January 8, both Fridays in this file include one that is a holiday
    {:ok, normal} = Schedule.normal_now(toronto("2027-01-08T08:15:00"))

    # it says we are guessing
    assert normal.out_of_date
    # it still has the weekday trains
    assert map_size(normal.times) == 2
  end

  test "says so when there is no schedule at all" do
    # nothing was imported
    assert Schedule.normal_now() == {:error, :no_schedule}
  end

  test "a bad file changes nothing" do
    # a good one first
    good = Importer.import_file(ScheduleZip.make(), "v1")

    # a file with no trains in it
    empty = ScheduleZip.make(files: %{"trips.txt" => "route_id,service_id,trip_id\n"})
    assert_raise RuntimeError, ~r/no subway trains/, fn -> Importer.import_file(empty, "v2") end

    # a file that was cut off half way
    broken = ScheduleZip.make()
    File.write!(broken, binary_part(File.read!(broken), 0, 400))
    assert_raise MatchError, fn -> Importer.import_file(broken, "v3") end

    # the good one is still the only one
    assert [%{id: id}] = Repo.all(Version)
    assert id == good.id
  end

  test "schedules that ended long ago are deleted" do
    # one that ended years ago
    Importer.import_file(ScheduleZip.make(first: "20200101", last: "20200131"), "old")
    # one that ends far in the future
    new = Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "new")

    # only the new one is left
    assert [%{id: id}] = Repo.all(Version)
    assert id == new.id
    # and the old rows went with it
    assert Repo.query!("SELECT COUNT(DISTINCT version_id) FROM schedule_normals").rows == [[1]]
  end
end
