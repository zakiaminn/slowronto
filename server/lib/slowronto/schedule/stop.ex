# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# stop.ex
# One platform or station from a schedule

defmodule Slowronto.Schedule.Stop do
  # lets us describe a database table
  use Ecto.Schema

  # this table has no id column of its own
  @primary_key false
  # the table and its columns
  schema "schedule_stops" do
    # which schedule it came from
    field :version_id, :integer, primary_key: true
    # the TTC id of the stop
    field :stop_id, :string, primary_key: true
    # the name people see
    field :name, :string
    # how far north it is
    field :lat, :float
    # how far east it is
    field :lon, :float
    # the station a platform belongs to
    field :parent_id, :string
  end
end
