# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# feed_data.ex
# Feed data for the tests: real downloads we saved, and small made-up ones

defmodule Slowronto.FeedData do
  # shorter names for the feed format
  alias Slowronto.Feeds.Messages.{FeedEntity, FeedHeader, FeedMessage}
  alias Slowronto.Feeds.Messages.{StopTimeEvent, StopTimeUpdate, TripDescriptor, TripUpdate}
  alias Slowronto.Feeds.Messages.VehicleDescriptor

  # opens a real download saved on December 23, 2026 at about 6:41 a.m.
  def recorded(name) do
    # they are saved as gzip files
    Path.join([__DIR__, "..", "fixtures", "feeds", "#{name}.pb.gz"])
    |> File.read!()
    |> :zlib.gunzip()
  end

  # makes a feed with one item for each train
  def feed(trains, made_at) do
    # number the trains so each has its own id
    entities =
      for {train, number} <- Enum.with_index(trains),
          do: %FeedEntity{id: "#{number}", trip_update: train}

    # put the top on it and turn it into bytes
    FeedMessage.encode(%FeedMessage{
      header: %FeedHeader{gtfs_realtime_version: "2.0", timestamp: made_at},
      entity: entities
    })
  end

  # makes one train on line 1 with stops like {"A", time}
  def train(trip_id, stops, extra \\ []) do
    # number the stops in order
    updates =
      for {{stop, time}, order} <- Enum.with_index(stops, 1) do
        %StopTimeUpdate{stop_sequence: order, stop_id: stop, arrival: %StopTimeEvent{time: time}}
      end

    # put it together, extra can change how the trip is marked and say which vehicle it is
    {vehicle, extra} = Keyword.pop(extra, :vehicle)

    %TripUpdate{
      trip: struct(%TripDescriptor{trip_id: trip_id, route_id: "1"}, extra),
      vehicle: vehicle && %VehicleDescriptor{id: vehicle},
      stop_time_update: updates
    }
  end
end
