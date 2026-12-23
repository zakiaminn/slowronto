# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# version.ex
# One schedule file that we imported

defmodule Slowronto.Schedule.Version do
  # lets us describe a database table
  use Ecto.Schema

  # the table and its columns
  schema "schedule_versions" do
    # when the city last changed the file
    field :source_updated_at, :string
    # the first day it covers
    field :starts_on, :date
    # the last day it covers
    field :ends_on, :date
    # when we imported it
    timestamps(type: :utc_datetime, updated_at: false)
  end
end
