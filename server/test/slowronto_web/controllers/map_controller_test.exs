# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# map_controller_test.exs
# Checks the stations and tracks we send to browsers

defmodule SlowrontoWeb.MapControllerTest do
  # use the shared page setup
  use SlowrontoWeb.ConnCase

  # shorter names for the modules we use
  alias Slowronto.Schedule.Importer
  alias Slowronto.ScheduleZip

  test "sends the stations and tracks", %{conn: conn} do
    # a schedule that covers any day the tests run
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    # ask for the map
    conn = get(conn, ~p"/map.json")
    # three stations and the two tracks between them
    assert %{"stations" => stations, "tracks" => tracks} = json_response(conn, 200)
    assert length(stations) == 3
    assert tracks == [["1", "First", "Second"], ["1", "Second", "Third"]]
    # the two platforms trains leave from, both going to the last station
    assert [["A", "First", "1", "Third"], ["B", "Second", "1", "Third"]] =
             json_response(conn, 200)["platforms"]

    # browsers may keep it for a while
    assert get_resp_header(conn, "cache-control") == ["public, max-age=300"]
  end

  test "a crowd of visitors does not make the same map again and again", %{conn: conn} do
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    # say each time the big table is read, this is the slow part
    test = self()

    :telemetry.attach(
      "count reads",
      [:slowronto, :repo, :query],
      fn _event, _times, info, _ ->
        if info.source == "schedule_normals", do: send(test, :read)
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach("count reads") end)

    # the first visitor needs it
    first = json_response(get(conn, ~p"/map.json"), 200)
    assert_received :read
    # everyone after that gets the same one
    for _ <- 1..5, do: assert(json_response(get(conn, ~p"/map.json"), 200) == first)
    refute_received :read

    # a new schedule has its own map, and its own number so browsers can tell
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v2")
    second = json_response(get(conn, ~p"/map.json"), 200)
    assert second["schedule"] > first["schedule"]
    assert second["stations"] == first["stations"]
  end

  test "says so when there is no schedule yet", %{conn: conn} do
    # nothing was imported
    conn = get(conn, ~p"/map.json")
    # the browser knows to try again
    assert json_response(conn, 503) == %{"error" => "the schedule is not ready yet"}
  end
end
