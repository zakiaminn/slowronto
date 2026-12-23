# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# subway_test.exs
# Checks the process that keeps arrivals and line states up to date

defmodule Slowronto.SubwayTest do
  # use the shared database setup, one test at a time because they share one store
  use Slowronto.DataCase

  # lets us wait for something to happen
  import Slowronto.Wait
  # lets us read what was logged
  import ExUnit.CaptureLog

  # shorter names for the modules we use
  alias Slowronto.{Feeds, ScheduleZip, Subway}
  alias Slowronto.Feeds.Store
  alias Slowronto.Schedule.Importer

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
  defp train(now), do: %{line: "1", stops: [%{stop_id: "A", time: now + 60}]}

  test "it works with nothing at all, and picks up new trains", %{now: now} do
    # nobody asked it to do anything yet
    assert Subway.latest() == %{arrivals: %{}, gaps: %{}, lines: %{}}
    # no schedule and no feeds
    start_supervised!({Subway, []})
    assert_receive {:feed_updated, :subway_now}, @patience
    assert Subway.latest() == %{arrivals: %{}, gaps: %{}, lines: %{}}

    # a schedule and a train show up
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    Store.put_data(:subway_trips, [train(now)], now)
    Feeds.announce(:subway_trips)
    # it works out the new answer and says so
    assert_receive {:feed_updated, :subway_now}, @patience
    assert %{arrivals: %{"A" => [time]}, lines: %{"1" => :running}} = Subway.latest()
    assert time == now + 60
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
        Store.put_data(:subway_trips, [:nonsense], now)
        send(pid, :look_again)
        # this waits until it is done with the message before
        :sys.get_state(pid)
      end)

    assert log =~ "could not work out the subway"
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
end
