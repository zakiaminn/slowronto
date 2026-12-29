# Code Created by: Zaki Amin Ahmad
# December 28, 2026
# first_train.ex
# When the first train of the day is planned at a platform

defmodule Slowronto.Schedule.FirstTrain do
  # lets us describe a database table
  use Ecto.Schema

  # this table has no id column of its own
  @primary_key false
  # the table and its columns
  schema "schedule_first_trains" do
    # which schedule it came from
    field :version_id, :integer, primary_key: true
    # the kind of day
    field :day_type, :string, primary_key: true
    # the line
    field :line, :string, primary_key: true
    # the platform
    field :stop_id, :string, primary_key: true
    # seconds since the start of the service day
    field :seconds, :integer
  end
end
