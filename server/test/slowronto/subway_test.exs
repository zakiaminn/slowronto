# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# subway_test.exs
# Checks the process that keeps arrivals, delays and line states up to date

defmodule Slowronto.SubwayTest do
  # use the shared database setup, one test at a time because they share one store
  use Slowronto.DataCase

  # lets us wait for something to happen
  import Slowronto.Wait
  # lets us read what was logged
  import ExUnit.CaptureLog

  # shorter names for the modules we use
  alias Slowronto.{Feeds, MadeUpLine, ScheduleZip, Subway}
  alias Slowronto.Feeds.{Decoder, Store}
  alias Slowronto.Schedule.Importer
  alias Slowronto.Subway.Board

  # how long to wait for an answer, the first one can take a while on a busy computer
  @patience 2000

  setup do
    # start with an empty store
    :ets.delete_all_objects(Store)
    # listen like the web side does
    Feeds.subscribe()
    # the time now
    {:ok, now: System.os_time(:second)}
  end

  # one train on line 1 that is a minute away from the first platform
  defp train(now),
    do: %{line: "1", vehicle_id: "101", stops: [%{stop_id: "A", time: now + 60}]}

  # an hour of the made-up line that ends now, saved like the process does it
  # and the last download in the store, so the process only has to look once
  defp save_hour(now, changes) do
    MadeUpLine.save_schedule()
    changes = [start: now - 3600] ++ changes
    Store.put_data(:subway_history, MadeUpLine.history(59.5, changes), now)
    bytes = changes |> MadeUpLine.run() |> MadeUpLine.download(now)
    {:ok, trips, ^now} = Decoder.decode(:trips, bytes, now)
    Store.put_data(:subway_trips, trips, now)
  end

  # starts the process and waits for its first answer
  defp first_answer do
    start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience
    Subway.latest()
  end

  test "it works with nothing at all, and picks up new trains", %{now: now} do
    # nobody asked it to do anything yet
    assert Subway.latest() == Board.empty()
    # no schedule and no feeds
    start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience
    assert Subway.latest() == Board.empty()

    # a schedule and a train show up
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    Feeds.announce(:subway_trips)
    # it works out the new answer and says so
    assert_receive {:feed_updated, :subway_now}, @patience
    assert %{arrivals: %{"A" => [time]}, lines: %{"1" => :running}} = Subway.latest()
    assert time == now + 60
  end

  test "browsers only hear about the subway when something changed", %{now: now} do
    # a train and a first answer
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    pid = start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience

    # the timer goes off but the trains, the alerts and the schedule are the same
    send(pid, :look_again)
    # browsers only hear that we are still here
    assert_receive {:feed_updated, :nothing_new}, @patience
    refute_received {:feed_updated, :subway_now}
    # the answer counts as new, or it would get too old
    assert {:ok, %{lines: %{"1" => :running}}, saved_at} = Store.data(:subway_now)
    assert saved_at >= now

    # a new schedule is something else
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v2")
    before = Subway.latest().schedule
    send(pid, :look_again)
    assert_receive {:feed_updated, :subway_now}, @patience
    assert Subway.latest().schedule > before
  end

  test "it says when the schedule has ended and normal is only a guess", %{now: _now} do
    # one that ended this week, or a few days ago when this test runs later
    ended = Date.add(Date.utc_today(), -2)
    first = Calendar.strftime(Date.add(ended, -20), "%Y%m%d")
    zip = ScheduleZip.make(first: first, last: Calendar.strftime(ended, "%Y%m%d"))
    Importer.import_file(zip, "v1")
    assert %{guessing: true, schedule: id} = first_answer()
    assert is_integer(id)
  end

  test "news about buses does not make it work", %{now: _now} do
    # start it and wait for the first answer
    start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience
    # buses moved
    Feeds.announce(:surface_vehicles)
    # nothing new from the subway
    refute_receive {:feed_updated, :subway_now}, 100
  end

  test "a feed that stops is noticed without any news from it", %{now: now} do
    # a train from a feed that is still fine
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    pid = start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience
    assert %{lines: %{"1" => :running}} = Subway.latest()

    # the same data is now too old, and only the timer goes off
    Store.put_data(:subway_trips, [train(now)], now - 500)
    send(pid, :look_again)
    assert_receive {:feed_updated, :subway_now}, @patience
    # the train is gone and the line is not called running any more
    assert %{arrivals: none, lines: %{"1" => state}} = Subway.latest()
    assert none == %{}
    refute state == :running
  end

  test "data that makes no sense does not stop it", %{now: now} do
    # a good answer first
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    pid = start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience

    # then nonsense, which it writes in the log
    log =
      capture_log(fn ->
        Store.put_data(:subway_trips, [%{line: "1", stops: :nonsense}], now)
        send(pid, :look_again)
        # this waits until it is done with the message before
        :sys.get_state(pid)
      end)

    assert log =~ "could not work out the subway"
    # browsers hear about it too, in case the last good answer is too old by now
    assert_receive {:feed_updated, :subway_now}, @patience
    # it is the same process, and the last good answer is still there
    assert Process.whereis(Subway) == pid
    assert %{lines: %{"1" => :running}} = Subway.latest()

    # good data works again
    Store.put_data(:subway_trips, [train(now)], now)
    send(pid, :look_again)
    assert_receive {:feed_updated, :subway_now}, @patience
  end

  test "the last answer is still there after a crash", %{now: now} do
    # a train and a running process
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    pid = start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience

    # kill it, the answer is not lost
    Process.exit(pid, :kill)
    assert %{lines: %{"1" => :running}} = Subway.latest()
    # a new one takes its place and works
    wait_until(fn -> Process.whereis(Subway) not in [nil, pid] end)
    assert_receive {:feed_updated, :subway_now}, @patience
  end

  test "a slow ride goes all the way from the feed to the answer", %{now: now} do
    # 3 extra minutes on each ride from station 4 to station 8
    save_hour(now, slow: {4, 8, 180})
    answer = first_answer()
    assert answer.lines == %{"1" => :slow}
    # the names come from the schedule
    assert [%{kind: :slow, line: "1", from: "Station 4", to: "Station 8"} = delay] = answer.delays
    assert delay.minutes in 11..13
    # 12 minutes on a line that takes 26
    assert answer.slowness["1"] > 1.3 and answer.slowness["1"] < 1.6
    # 10 minutes is normal for this trip
    assert ["Station 8", 600, right_now] = answer.trips["P4"]
    assert right_now in 1260..1380
  end

  test "normal service is called normal", %{now: now} do
    save_hour(now, [])
    assert %{lines: %{"1" => :normal}, delays: [], slowness: %{"1" => 1.0}} = first_answer()
  end

  test "old trains are not called slow", %{now: now} do
    # the feed stopped 3 minutes ago in the middle of a delay
    save_hour(now - 180, slow: {4, 8, 180})
    answer = first_answer()
    assert %{lines: %{"1" => :no_data}, delays: [], arrivals: none} = answer
    assert none == %{}
    # only the normal time of each trip is left
    assert answer.trips["P4"] == ["Station 8", 600, nil]
  end

  test "no service comes from the alerts, but not from old ones", %{now: now} do
    save_hour(now, [])

    alert = %{
      id: "1",
      effect: :no_service,
      text: "",
      lines: ["1"],
      stops: ~w(P2 P3 P4),
      periods: []
    }

    Store.put_data(:subway_alerts, [alert], now)
    answer = first_answer()
    assert answer.lines == %{"1" => :no_service}

    assert [%{kind: :no_service, from: "Station 2", to: "Station 4", slowness: 5.0}] =
             answer.delays

    # the alerts stop coming in, so we do not know if it is still true
    Store.put_data(:subway_alerts, [alert], now - 300)
    send(Subway, :look_again)
    assert_receive {:feed_updated, :subway_now}, @patience
    assert %{lines: %{"1" => :normal}, delays: []} = Subway.latest()
  end

  test "a history that makes no sense does not take the next trains away", %{now: now} do
    # good trains, but what we remember is broken
    save_hour(now, [])
    Store.put_data(:subway_history, %{}, now)
    log = capture_log(fn -> assert %{delays: [], arrivals: %{"P5" => _}} = first_answer() end)
    assert log =~ "could not measure the delays"

    # it starts over, so the next download is fine
    {:ok, trips, _} = Feeds.latest(:subway_trips)
    Store.put_data(:subway_trips, trips, now + 1)
    send(Subway, :look_again)
    assert_receive {:feed_updated, :subway_now}, @patience
    assert {:ok, %{looks: [_]}, _} = Store.data(:subway_history)
    # trains are running but we did not see enough of them yet
    assert Subway.latest().lines == %{"1" => :running}
  end

  test "an answer that is too old is not shown", %{now: now} do
    # something kept going wrong for 5 minutes
    Store.put_data(:subway_now, %{Board.empty() | lines: %{"1" => :slow}}, now - 300)
    assert Subway.latest() == Board.empty()
  end
end
