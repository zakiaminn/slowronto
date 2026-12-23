# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# 20261223113000_create_schedule_tables.exs
# Makes the tables that hold the processed schedule

defmodule Slowronto.Repo.Migrations.CreateScheduleTables do
  # makes this a database migration
  use Ecto.Migration

  # the change to make, Ecto can also undo it
  def change do
    # one row for each schedule file we imported
    create table(:schedule_versions) do
      # when the city last changed the file, we use it to spot new ones
      add :source_updated_at, :string, null: false
      # the first day the schedule covers
      add :starts_on, :date, null: false
      # the last day the schedule covers
      add :ends_on, :date, null: false
      # when we imported it
      timestamps(type: :utc_datetime, updated_at: false)
    end

    # never import the same file twice
    create unique_index(:schedule_versions, [:source_updated_at])

    # platforms and stations
    create table(:schedule_stops, primary_key: false) do
      # which schedule it came from, deleted along with it
      add :version_id, references(:schedule_versions, on_delete: :delete_all), primary_key: true
      # the TTC id of the stop
      add :stop_id, :string, primary_key: true
      # the name people see
      add :name, :string, null: false
      # how far north it is
      add :lat, :float, null: false
      # how far east it is
      add :lon, :float, null: false
      # the station a platform belongs to
      add :parent_id, :string
    end

    # which kind of service runs on each date
    create table(:schedule_days, primary_key: false) do
      # which schedule it came from, deleted along with it
      add :version_id, references(:schedule_versions, on_delete: :delete_all), primary_key: true
      # the date
      add :date, :date, primary_key: true
      # the kind of day, dates with the same trains share it
      add :day_type, :string, null: false
    end

    # normal ride times and gaps between trains
    create table(:schedule_normals, primary_key: false) do
      # which schedule it came from, deleted along with it
      add :version_id, references(:schedule_versions, on_delete: :delete_all), primary_key: true
      # the kind of day
      add :day_type, :string, primary_key: true
      # the hour of the service day, it can go past 24
      add :hour, :integer, primary_key: true
      # the line
      add :line, :string, primary_key: true
      # the platform the ride starts at
      add :from_stop, :string, primary_key: true
      # the next platform
      add :to_stop, :string, primary_key: true
      # the normal ride time in seconds
      add :ride_seconds, :float, null: false
      # the normal time between trains in seconds
      add :gap_seconds, :float, null: false
    end
  end
end
