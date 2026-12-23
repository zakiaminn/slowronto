# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# poller_test.exs
# Checks the feed processes with made-up answers instead of the web

defmodule Slowronto.Feeds.PollerTest do
  # these tests share one store so they run one at a time
  use ExUnit.Case

  # lets us catch log messages, make small feeds and wait for things
  import ExUnit.CaptureLog
  import Slowronto.{FeedData, Wait}

  # shorter names for the modules we use
  alias Slowronto.{Feeds, Http}
  alias Slowronto.Feeds.{Poller, Store}

  # let every process use the made-up answers
  setup {Req.Test, :set_req_test_to_shared}

  setup do
    # start every test with an empty store
    :ets.delete_all_objects(Store)
    # listen for news about feeds
    Feeds.subscribe()
    # the time now
    {:ok, now: System.os_time(:second)}
  end

  # sends this answer to every request and tells the test about it
  defp answer(status, bytes) do
    # remember who the test is
    test = self()

    Req.Test.stub(Http, fn conn ->
      # say that somebody asked
      send(test, {:asked, conn.host, Plug.Conn.get_req_header(conn, "user-agent")})
      # send the answer
      Plug.Conn.send_resp(conn, status, bytes)
    end)
  end

  # a feed with one train that is coming in a minute
  defp good_feed(now, trip \\ "t1"), do: feed([train(trip, [{"A", now + 60}])], now)

  # asks the process to download now, and waits until it is done
  defp poll_now(poller) do
    # the same message it sends itself
    send(poller, :poll)
    # this only answers after the download is finished
    :sys.get_state(poller)
  end

  test "downloads right away, keeps the data and tells listeners", %{now: now} do
    # the TTC is working
    answer(200, good_feed(now))
    # start one feed
    start_supervised!({Poller, :subway_trips})

    # we hear about it
    assert_receive {:feed_updated, :subway_trips}, 1000
    # it asked the right place and said who we are
    assert_received {:asked, "gtfsrt.ttc.ca", ["Slowronto/0.1" <> _]}
    # the data is there
    assert {:ok, [%{trip_id: "t1", line: "1"}], ^now} = Feeds.latest(:subway_trips)
    # it counts as live, and the feeds we did not start have nothing
    assert %{state: :live} = Feeds.status(now).subway_trips
    assert %{state: :no_data, age_seconds: nil} = Feeds.status(now).surface_trips
  end

  test "an empty answer keeps the last good trains", %{now: now} do
    # one good answer first
    answer(200, good_feed(now))
    poller = start_supervised!({Poller, :subway_trips})
    assert_receive {:feed_updated, :subway_trips}, 1000

    # then a real empty one
    answer(200, recorded("subway_trips_empty"))
    # it is not an error, so the next download is still in 30 seconds
    assert %{errors: 0} = poll_now(poller)

    # the train is still there and nobody was told about new data
    assert {:ok, [%{trip_id: "t1"}], ^now} = Feeds.latest(:subway_trips)
    refute_received {:feed_updated, :subway_trips}
  end

  test "an empty alert list is a real answer", %{now: now} do
    # there was an alert
    answer(200, recorded("subway_alerts"))
    poller = start_supervised!({Poller, :subway_alerts})
    assert_receive {:feed_updated, :subway_alerts}, 1000
    assert {:ok, [%{id: "83023"}], _} = Feeds.latest(:subway_alerts)

    # now the problem is over
    answer(200, feed([], now))
    poll_now(poller)
    # the alert has to go away
    assert {:ok, [], ^now} = Feeds.latest(:subway_alerts)
    assert_received {:feed_updated, :subway_alerts}
  end

  test "errors keep the last good data, and one good answer fixes it", %{now: now} do
    # one good answer first
    answer(200, good_feed(now))
    poller = start_supervised!({Poller, :subway_trips})
    assert_receive {:feed_updated, :subway_trips}, 1000

    # catch what it logs
    log =
      capture_log(fn ->
        # the TTC blocks us, then sends a web page instead of a feed
        answer(403, "no")
        assert %{errors: 1} = poll_now(poller)
        answer(200, "<html>oops</html>")
        assert %{errors: 2} = poll_now(poller)
      end)

    # it only logs the first one
    assert log =~ "feed subway_trips stopped working: the feed answered with code 403"
    refute log =~ "could not be read"
    # the train is still there
    assert {:ok, [%{trip_id: "t1"}], ^now} = Feeds.latest(:subway_trips)

    # the TTC works again
    answer(200, good_feed(now + 1, "t2"))
    assert %{errors: 0} = poll_now(poller)
    # the new train is there
    assert {:ok, [%{trip_id: "t2"}], _} = Feeds.latest(:subway_trips)
  end

  test "the same download again is not news, and an older one never replaces a newer one", %{
    now: now
  } do
    # one good answer first
    answer(200, good_feed(now))
    poller = start_supervised!({Poller, :subway_trips})
    assert_receive {:feed_updated, :subway_trips}, 1000

    # the same download again, so there is nothing to tell
    assert %{errors: 0} = poll_now(poller)
    refute_received {:feed_updated, :subway_trips}

    # the TTC has more than one server, and one of them can be behind
    answer(200, good_feed(now - 10, "old"))
    assert %{errors: 0} = poll_now(poller)
    # the newer train stays
    assert {:ok, [%{trip_id: "t1"}], ^now} = Feeds.latest(:subway_trips)
    refute_received {:feed_updated, :subway_trips}
  end

  test "waits longer after each error, up to 5 minutes" do
    # 30 seconds normally, then double each time
    assert Enum.map([0, 1, 2, 3, 4, 50], &Poller.wait_after/1) == [30, 60, 120, 240, 300, 300]
  end

  test "keeps 30 seconds between downloads even after a restart" do
    # never asked before
    assert Poller.first_wait(nil, 1000) == 0
    # asked 10 seconds ago
    assert Poller.first_wait(990, 1000) == 20
    # asked long ago
    assert Poller.first_wait(500, 1000) == 0
    # the clock jumped back, so do not wait forever
    assert Poller.first_wait(9000, 1000) == 30
  end

  test "data gets old by its own time, not by when we downloaded it", %{now: now} do
    # the TTC keeps sending the same old file
    answer(200, feed([train("t1", [{"A", now + 60}])], now - 300))
    start_supervised!({Poller, :subway_trips})
    assert_receive {:feed_updated, :subway_trips}, 1000
    # we just got it, but it is still 5 minutes old
    assert %{state: :old, age_seconds: 300} = Feeds.status(now).subway_trips
  end

  test "all the feeds can crash together, again and again, and nothing else notices", %{now: now} do
    # swap the quiet test setup for the real one with all four feeds
    :ok = Supervisor.terminate_child(Slowronto.Supervisor, Feeds.Supervisor)

    # put the quiet one back at the end
    on_exit(fn -> {:ok, _} = Supervisor.restart_child(Slowronto.Supervisor, Feeds.Supervisor) end)

    # the TTC is working
    answer(200, good_feed(now))
    boss = start_supervised!({Feeds.Supervisor, poll: true})

    # the three feeds that need trains or alerts all report in, vehicles has no vehicles in this file
    for feed <- [:subway_trips, :subway_alerts, :surface_trips],
        do: assert_receive({:feed_updated, ^feed}, 1000)

    # wait until all four have asked once
    for _ <- 1..4, do: assert_receive({:asked, _, _}, 1000)

    # kill all four feeds, three times in a row
    for _ <- 1..3, name <- Feeds.names() do
      # find it
      old = Process.whereis(Poller.process_name(name))
      # kill it in a way it cannot stop
      Process.exit(old, :kill)
      # a new one takes its place
      wait_until(fn -> Process.whereis(Poller.process_name(name)) not in [nil, old] end)
    end

    # the group itself never went down, and neither did the website
    assert Process.alive?(boss)
    assert Process.whereis(SlowrontoWeb.Endpoint)
    # the last good train is still there
    assert {:ok, [%{trip_id: "t1"}], ^now} = Feeds.latest(:subway_trips)
    # and nobody asked the TTC again early
    refute_received {:asked, _, _}
  end
end
