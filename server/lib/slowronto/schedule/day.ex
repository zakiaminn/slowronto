# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# day.ex
# Says which kind of service runs on one date

defmodule Slowronto.Schedule.Day do
  # lets us describe a database table
  use Ecto.Schema

  # this table has no id column of its own
  @primary_key false
  # the table and its columns
  schema "schedule_days" do
    # which schedule it came from
    field :version_id, :integer, primary_key: true
    # the date
    field :date, :date, primary_key: true
    # the kind of day
    field :day_type, :string
  end
end
