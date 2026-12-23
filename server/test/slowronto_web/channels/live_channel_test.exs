# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# live_channel_test.exs
# Checks what a browser gets from the live channel

defmodule SlowrontoWeb.LiveChannelTest do
  # these tests share one store so they run one at a time
  use ExUnit.Case

  # lets a test act like a browser, and use saved feed data
  import Phoenix.ChannelTest
  import Slowronto.{FeedData, Wait}

  # shorter names for the modules we use
  alias Slowronto.Feeds
  alias Slowronto.Feeds.{Decoder, Store}
  alias Slowronto.Subway.Board
  alias SlowrontoWeb.{BrowserSocket, LiveData, LiveUpdates}

  # the web server the tests talk to
  @endpoint SlowrontoWeb.Endpoint

  setup do
    # start every test with an empty store
    :ets.delete_all_objects(Store)
    # the time now
    {:ok, now: System.os_time(:second)}
  end

  # connects and joins like a browser does
  defp join_live do
    # open the connection
    {:ok, socket} = connect(BrowserSocket, %{})
    # join the topic
    {:ok, _reply, socket} = subscribe_and_join(socket, "live", %{})
    # hand it back
    socket
  end

  # one bus, with a line or without
  defp vehicle(line), do: %{vehicle_id: "4401", line: line, lat: 43.651234, lon: -79.392345}

  # one alert that is active between two times
  defp alert(id, periods),
    do: %{
      id: id,
      effect: :no_service,
      text: "words",
      lines: ["1"],
      stops: ["A"],
      periods: periods
    }

  test "a browser gets everything right after it joins", %{now: now} do
    # some data from before it joined
    Store.put_data(:surface_vehicles, [vehicle("501"), vehicle(nil), vehicle("")], now - 20)
    Store.put_data(:subway_alerts, [alert("1", [{now - 60, nil}])], now)
    # join
    join_live()

    # it gets one message with all of it
    assert_push "update", update
    # the bus with a line, in short numbers, and not the two that are not on a trip
    assert update.vehicles == [["4401", 6512, 6077]]
    # only the parts of the alert it needs
    assert update.alerts == [%{id: "1", effect: :no_service, text: "words", lines: ["1"]}]
    # how old things are, with nothing for feeds we never got
    assert %{surface_vehicles: age, subway_trips: nil} = update.ages
    assert age in 20..21
    assert update.old_after == 120
  end

  test "a browser that joins before there is any data still gets an answer" do
    # nothing is in the store
    join_live()
    # empty lists and no ages
    assert_push "update", %{vehicles: [], alerts: [], ages: %{subway_trips: nil}}
  end

  test "new data goes to every browser, with only the part that changed", %{now: now} do
    # two browsers
    join_live()
    join_live()
    # each one gets its first message
    assert_push "update", %{vehicles: []}
    assert_push "update", %{vehicles: []}

    # new positions come in
    Store.put_data(:surface_vehicles, [vehicle("504")], now)
    Feeds.announce(:surface_vehicles)
    # both browsers hear about it, without the alerts because they did not change
    for _ <- 1..2 do
      assert_push "update", %{vehicles: [["4401", 6512, _]]} = update
      refute Map.has_key?(update, :alerts)
    end

    # new subway predictions only send the ages
    Store.put_data(:subway_trips, [%{}], now)
    Feeds.announce(:subway_trips)
    assert_push "update", %{ages: %{subway_trips: _}} = update
    assert update |> Map.keys() |> Enum.sort() == [:ages, :old_after]
  end

  test "arrivals are sent as seconds from now", %{now: now} do
    # one platform with two trains, and a line that is slow
    delay = %{kind: :slow, line: "1", from: "First", to: "Second", slowness: 2.4, minutes: 14}

    board = %{
      arrivals: %{"A" => [now + 60, now + 240]},
      gaps: %{"A" => 151},
      lines: %{"1" => :slow},
      delays: [delay],
      slowness: %{"1" => 1.2},
      trips: %{"A" => ["Second", 600, 1440]}
    }

    # it was worked out a while ago, which must not matter
    Store.put_data(:subway_now, board, now - 25)

    # a new browser gets it
    everything = LiveData.everything(now + 10)
    assert everything.arrivals == %{"A" => [50, 230]}
    assert everything.gaps == %{"A" => 151}
    # the rest is sent as it is
    for part <- [:lines, :delays, :slowness, :trips], do: assert(everything[part] == board[part])
    # so the site can say "no delays over 10 minutes"
    assert everything.smallest_delay == 10

    # open browsers get only this part and the ages
    keys = LiveData.changed(:subway_now, now) |> Map.keys() |> Enum.sort()
    assert keys == ~w(ages arrivals delays gaps lines old_after slowness smallest_delay trips)a
  end

  test "only alerts that are active now are sent", %{now: now} do
    # over, not started, active, active with no end, and one with no times
    alerts = [
      alert("over", [{now - 100, now - 50}]),
      alert("later", [{now + 50, nil}]),
      alert("now", [{now - 100, now + 100}]),
      alert("open", [{now - 100, 0}]),
      alert("always", [])
    ]

    # save them
    Store.put_data(:subway_alerts, alerts, now)
    # the first two are left out
    assert Enum.map(LiveData.everything(now).alerts, & &1.id) == ["now", "open", "always"]
  end

  test "a full message with real data stays small enough for phones", %{now: now} do
    # buses and streetcars from a real download at 6:41 a.m., with some twice to make it 1700
    # the most we saw in rush hour was 1442 on a trip
    {:ok, vehicles, _} = Decoder.decode(:vehicles, recorded("surface_vehicles"), now)
    vehicles = Enum.filter(vehicles, &(&1.line not in [nil, ""]))
    vehicles = vehicles |> Stream.cycle() |> Enum.take(1700)
    Store.put_data(:surface_vehicles, vehicles, now)
    # the real alert
    {:ok, alerts, _} = Decoder.decode(:alerts, recorded("subway_alerts"), now)
    Store.put_data(:subway_alerts, alerts, now)

    # the next trains, worked out from real predictions, and a gap for each platform
    {:ok, trips, made_at} = Decoder.decode(:trips, recorded("subway_trips"), 1_798_026_064)
    platforms = for trip <- trips, stop <- trip.stops, uniq: true, do: stop.stop_id
    times = Map.new(platforms, &{{"1", &1, "next"}, %{gap_seconds: 151.0}})

    # a very bad day: a trip for every platform to the station with the longest name,
    # and a slow part for every ten of them
    names = Map.new(platforms, &{&1, "Vaughan Metropolitan Centre"})

    measured =
      for platform <- platforms do
        direction = %{line: "1", platforms: {platform, platform}}
        %{direction: direction, from: 0, to: 1, normal: 600.5, extra: 612.3, long?: true}
      end

    delays =
      for {part, number} <- measured |> Enum.take_every(10) |> Enum.with_index(),
          # another line each time, or they would count as the same part
          do: %{
            kind: :slow,
            direction: %{part.direction | line: "#{number}"},
            from: 0,
            to: 1,
            slowness: 2.345,
            extra: 700
          }

    info = %{
      trips: trips,
      trips_live?: true,
      alerts: [],
      lines: ~w(1 2 4 5 6),
      times: times,
      names: names,
      measured: measured,
      delays: delays,
      slowness: Map.new(~w(1 2 4 5 6), &{&1, 1.234})
    }

    Store.put_data(:subway_now, Board.build(info, made_at), now)

    # turn it into the text that goes over the network
    message = Jason.encode!(LiveData.everything(now))
    # it really has the buses, the trips and the delays in it
    everything = LiveData.everything(now)
    assert length(everything.vehicles) == 1700
    assert map_size(everything.trips) > 130
    assert length(everything.delays) > 12
    # and it is under 50 KB
    assert byte_size(message) < 50_000
  end

  test "messages from a browser are ignored and do not break its connection" do
    # join and get the first message
    socket = join_live()
    assert_push "update", _
    # send nonsense
    push(socket, "nonsense", %{"a" => 1})
    # the channel answers us, so it is still running
    assert %{topic: "live"} = :sys.get_state(socket.channel_pid)
  end

  test "browsers keep getting updates after the sender crashes", %{now: now} do
    # a browser is open
    join_live()
    assert_push "update", _

    # kill the process that sends updates
    old = Process.whereis(LiveUpdates)
    Process.exit(old, :kill)
    # a new one takes its place
    wait_until(fn -> Process.whereis(LiveUpdates) not in [nil, old] end)
    # wait until it is ready
    :sys.get_state(LiveUpdates)

    # new data still gets to the browser, on the same connection
    Store.put_data(:surface_vehicles, [vehicle("510")], now)
    Feeds.announce(:surface_vehicles)
    assert_push "update", %{vehicles: [["4401", 6512, _]]}
  end
end
