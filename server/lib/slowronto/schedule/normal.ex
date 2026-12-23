# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# normal.ex
# The normal ride time and gap between trains for two neighbouring platforms in one hour

defmodule Slowronto.Schedule.Normal do
  # lets us describe a database table
  use Ecto.Schema

  # this table has no id column of its own
  @primary_key false
  # the table and its columns
  schema "schedule_normals" do
    # which schedule it came from
    field :version_id, :integer, primary_key: true
    # the kind of day
    field :day_type, :string, primary_key: true
    # the hour of the service day
    field :hour, :integer, primary_key: true
    # the line
    field :line, :string, primary_key: true
    # the platform the ride starts at
    field :from_stop, :string, primary_key: true
    # the next platform
    field :to_stop, :string, primary_key: true
    # the normal ride time in seconds
    field :ride_seconds, :float
    # the normal time between trains in seconds
    field :gap_seconds, :float
  end
end
