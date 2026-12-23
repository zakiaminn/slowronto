# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# messages.ex
# Describes the live feed format, called GTFS-Realtime, with only the parts we use
# the numbers come from the official format and must never change

# the times an alert is active
defmodule Slowronto.Feeds.Messages.TimeRange do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # when it starts, in seconds since 1970
  field :start, 1, optional: true, type: :uint64
  # when it ends, missing if nobody knows yet
  field :end, 2, optional: true, type: :uint64
end

# what an alert is about
defmodule Slowronto.Feeds.Messages.EntitySelector do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the line
  field :route_id, 2, optional: true, type: :string
  # the platform
  field :stop_id, 5, optional: true, type: :string
end

# some text in one language
defmodule Slowronto.Feeds.Messages.Translation do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the words
  field :text, 1, required: true, type: :string
  # the language, like "en"
  field :language, 2, optional: true, type: :string
end

# the same text in every language it has
defmodule Slowronto.Feeds.Messages.TranslatedString do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # one for each language
  field :translation, 1, repeated: true, type: Slowronto.Feeds.Messages.Translation
end

# one alert
defmodule Slowronto.Feeds.Messages.Alert do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # when it is active
  field :active_period, 1, repeated: true, type: Slowronto.Feeds.Messages.TimeRange
  # the lines and platforms it is about
  field :informed_entity, 5, repeated: true, type: Slowronto.Feeds.Messages.EntitySelector
  # a number for what kind of problem it is
  field :effect, 7, optional: true, type: :uint32
  # the words of the alert
  field :header_text, 10, optional: true, type: Slowronto.Feeds.Messages.TranslatedString
end

# which trip something is about
defmodule Slowronto.Feeds.Messages.TripDescriptor do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the TTC id of the trip
  field :trip_id, 1, optional: true, type: :string
  # a number that says if the trip is planned, added or cancelled
  field :schedule_relationship, 4, optional: true, type: :uint32
  # the line
  field :route_id, 5, optional: true, type: :string
end

# which vehicle something is about
defmodule Slowronto.Feeds.Messages.VehicleDescriptor do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the TTC id of the vehicle
  field :id, 1, optional: true, type: :string
end

# the time something happens at a stop
defmodule Slowronto.Feeds.Messages.StopTimeEvent do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # seconds since 1970
  field :time, 2, optional: true, type: :int64
end

# one stop a train is coming to
defmodule Slowronto.Feeds.Messages.StopTimeUpdate do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # its place in the trip
  field :stop_sequence, 1, optional: true, type: :uint32
  # when the train gets there
  field :arrival, 2, optional: true, type: Slowronto.Feeds.Messages.StopTimeEvent
  # when the train leaves
  field :departure, 3, optional: true, type: Slowronto.Feeds.Messages.StopTimeEvent
  # the platform
  field :stop_id, 4, optional: true, type: :string
  # a number that says if the stop is skipped
  field :schedule_relationship, 5, optional: true, type: :uint32
end

# all the stops one train is coming to
defmodule Slowronto.Feeds.Messages.TripUpdate do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # which trip it is
  field :trip, 1, required: true, type: Slowronto.Feeds.Messages.TripDescriptor
  # the stops
  field :stop_time_update, 2, repeated: true, type: Slowronto.Feeds.Messages.StopTimeUpdate
  # which vehicle it is
  field :vehicle, 3, optional: true, type: Slowronto.Feeds.Messages.VehicleDescriptor
end

# a place on the map
defmodule Slowronto.Feeds.Messages.Position do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # how far north
  field :latitude, 1, required: true, type: :float
  # how far east
  field :longitude, 2, required: true, type: :float
  # which way it faces, in degrees from north
  field :bearing, 3, optional: true, type: :float
end

# where one vehicle is
defmodule Slowronto.Feeds.Messages.VehiclePosition do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the trip it is on, missing if it is not on one
  field :trip, 1, optional: true, type: Slowronto.Feeds.Messages.TripDescriptor
  # where it is
  field :position, 2, optional: true, type: Slowronto.Feeds.Messages.Position
  # when it was there
  field :timestamp, 5, optional: true, type: :uint64
  # which vehicle it is
  field :vehicle, 8, optional: true, type: Slowronto.Feeds.Messages.VehicleDescriptor
end

# one thing in a feed, it has only one of the three parts filled in
defmodule Slowronto.Feeds.Messages.FeedEntity do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # its id
  field :id, 1, required: true, type: :string
  # true when it should be ignored
  field :is_deleted, 2, optional: true, type: :bool
  # predicted arrivals
  field :trip_update, 3, optional: true, type: Slowronto.Feeds.Messages.TripUpdate
  # where a vehicle is
  field :vehicle, 4, optional: true, type: Slowronto.Feeds.Messages.VehiclePosition
  # an alert
  field :alert, 5, optional: true, type: Slowronto.Feeds.Messages.Alert
end

# the top of a feed
defmodule Slowronto.Feeds.Messages.FeedHeader do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the version of the format, like "2.0"
  field :gtfs_realtime_version, 1, required: true, type: :string
  # when the feed was made
  field :timestamp, 3, optional: true, type: :uint64
end

# a whole feed
defmodule Slowronto.Feeds.Messages.FeedMessage do
  # lets us describe a message
  use Protobuf, syntax: :proto2
  # the top part
  field :header, 1, required: true, type: Slowronto.Feeds.Messages.FeedHeader
  # everything in it
  field :entity, 2, repeated: true, type: Slowronto.Feeds.Messages.FeedEntity
end
