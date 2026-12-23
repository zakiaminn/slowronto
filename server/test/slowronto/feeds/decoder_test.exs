# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# decoder_test.exs
# Checks that we read the feeds right, mostly with real downloads

defmodule Slowronto.Feeds.DecoderTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # lets us make small feeds
  import Slowronto.FeedData

  # shorter names for the modules we use
  alias Slowronto.Feeds.Decoder
  alias Slowronto.Feeds.Messages.{FeedEntity, FeedHeader, FeedMessage, Position, VehiclePosition}
  alias Slowronto.Feeds.Messages.{StopTimeEvent, StopTimeUpdate, TripDescriptor, TripUpdate}

  # counts all the stops in a list of trains
  defp stop_count(trains), do: trains |> Enum.map(&length(&1.stops)) |> Enum.sum()

  # the expected numbers below came from reading the same files with Python

  test "reads real subway predictions and drops the old ones from Line 6" do
    # read it as if it was the moment it was made
    {:ok, trains, made_at} = Decoder.decode(:trips, recorded("subway_trips"), 1_798_026_064)

    # the time in the file
    assert made_at == 1_798_026_064
    # 93 trains in the file but only 79 have good predictions
    assert length(trains) == 79
    assert stop_count(trains) == 385
    # Line 6 only had old predictions and Line 5 had none
    assert Enum.frequencies_by(trains, & &1.line) == %{"1" => 43, "2" => 32, "4" => 4}
  end

  test "reads real bus and streetcar predictions" do
    # this file has old times, repeats and stops with no time at all
    {:ok, trips, _} = Decoder.decode(:trips, recorded("surface_trips"), 1_798_026_068)
    # what is left after cleaning
    assert length(trips) == 1875
    assert stop_count(trips) == 28_351
    # nothing without a time got through
    assert Enum.all?(trips, fn trip -> Enum.all?(trip.stops, &is_integer(&1.time)) end)
  end

  test "reads real vehicle positions" do
    # read it
    {:ok, vehicles, _} = Decoder.decode(:vehicles, recorded("surface_vehicles"), 1_798_026_068)
    # every vehicle in the file
    assert length(vehicles) == 1545
    # they are all around Toronto
    assert Enum.all?(vehicles, &(&1.lat > 43.4 and &1.lat < 44.1))
    assert Enum.all?(vehicles, &(&1.lon > -79.9 and &1.lon < -78.9))
  end

  test "reads the real Line 5 alert" do
    # there was one alert that morning
    {:ok, [alert], _} = Decoder.decode(:alerts, recorded("subway_alerts"), 1_798_026_066)
    # what kind it is and which line
    assert %{id: "83023", effect: :significant_delays, lines: ["5"]} = alert
    # the words
    assert alert.text =~ "Line 5 Eglinton: Delays westbound from Kennedy to Mount Dennis"
    # it lists platforms, and it has no end time yet
    assert "16067" in alert.stops
    assert [{1_798_023_166, nil}] = alert.periods
  end

  test "a real empty subway answer is an empty list, not an error" do
    # the TTC sends these a few times an hour
    assert Decoder.decode(:trips, recorded("subway_trips_empty"), 1_798_026_004) ==
             {:ok, [], 1_798_026_004}
  end

  test "drops predictions more than 2 minutes old and repeated platforms" do
    # one too old, one just new enough, one good and a repeat of it
    bytes = feed([train("t1", [{"A", 879}, {"B", 880}, {"C", 1100}, {"C", 1200}])], 1000)
    # read it at second 1000
    {:ok, [%{stops: stops}], 1000} = Decoder.decode(:trips, bytes, 1000)
    # the last C wins
    assert Enum.map(stops, &{&1.stop_id, &1.time}) == [{"B", 880}, {"C", 1200}]
  end

  test "a platform that is there twice does not make a train jump ahead" do
    # a real train at 7:13 a.m., with North York Centre before and after Sheppard-Yonge
    bytes = feed([train("t1", [{"NY", 60}, {"SY", 240}, {"F", 240}, {"NY", 360}, {"F", 480}])], 1)
    {:ok, [%{stops: stops}], 1} = Decoder.decode(:trips, bytes, 1)
    # the later times are in the order the stations are in
    assert Enum.map(stops, & &1.stop_id) == ["SY", "NY", "F"]
  end

  test "drops cancelled trips and skipped stops" do
    # a cancelled train
    cancelled = train("t1", [{"A", 1100}], schedule_relationship: 3)
    # a train that skips its second stop and only has a departure for its third
    skipping = %TripUpdate{
      trip: %TripDescriptor{trip_id: "t2", route_id: "1"},
      stop_time_update: [
        %StopTimeUpdate{stop_id: "A", stop_sequence: 1, arrival: %StopTimeEvent{time: 1100}},
        %StopTimeUpdate{
          stop_id: "B",
          stop_sequence: 2,
          arrival: %StopTimeEvent{time: 1200},
          schedule_relationship: 1
        },
        %StopTimeUpdate{stop_id: "C", stop_sequence: 3, departure: %StopTimeEvent{time: 1300}}
      ]
    }

    # read both
    {:ok, trains, _} = Decoder.decode(:trips, feed([cancelled, skipping], 1000), 1000)
    # only the second train is left, without its skipped stop
    assert [%{trip_id: "t2", stops: stops}] = trains
    assert Enum.map(stops, &{&1.stop_id, &1.order, &1.time}) == [{"A", 1, 1100}, {"C", 3, 1300}]
  end

  test "answers that are not feeds are errors, not crashes" do
    # an error page, half a download, nothing at all, and a feed with no time on it
    half = binary_part(recorded("subway_trips"), 0, 500)

    for bytes <- ["<html>Service Unavailable</html>", half, "", feed([], nil)] do
      # each one gives a reason
      assert {:error, reason} = Decoder.decode(:trips, bytes, 1000)
      assert is_binary(reason)
    end
  end

  test "a bus with a place that makes no sense is left out" do
    # the format allows places that are not a number, and some systems send zeros when they are lost
    places = [{43.65, -79.38}, {:nan, -79.38}, {43.65, :infinity}, {0.0, 0.0}]

    entities =
      for {{lat, lon}, number} <- Enum.with_index(places) do
        position = %Position{latitude: lat, longitude: lon}
        %FeedEntity{id: "#{number}", vehicle: %VehiclePosition{position: position}}
      end

    header = %FeedHeader{gtfs_realtime_version: "2.0", timestamp: 1000}
    bytes = FeedMessage.encode(%FeedMessage{header: header, entity: entities})
    # only the real one is left
    assert {:ok, [%{lat: lat}], 1000} = Decoder.decode(:vehicles, bytes, 1000)
    assert_in_delta lat, 43.65, 0.001
  end

  test "a feed from the future is not a good feed" do
    # a clock that is a little ahead is fine
    assert {:ok, [], 1060} = Decoder.decode(:alerts, feed([], 1060), 1000)
    # an hour ahead would look new for an hour, even if nothing came after it
    assert {:error, "the feed was made in the future"} =
             Decoder.decode(:alerts, feed([], 4600), 1000)
  end
end
