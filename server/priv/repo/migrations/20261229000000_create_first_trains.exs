# Code Created by: Zaki Amin Ahmad
# December 28, 2026
# 20261229000000_create_first_trains.exs
# Makes the table with the first planned train of the day at each platform

defmodule Slowronto.Repo.Migrations.CreateFirstTrains do
  # makes this a database migration
  use Ecto.Migration

  # adds the table
  def up do
    # the first train at each platform for each kind of day
    create table(:schedule_first_trains, primary_key: false) do
      # which schedule it came from, deleted along with it
      add :version_id, references(:schedule_versions, on_delete: :delete_all), primary_key: true
      # the kind of day
      add :day_type, :string, primary_key: true
      # the line
      add :line, :string, primary_key: true
      # the platform
      add :stop_id, :string, primary_key: true
      # seconds since the start of the service day
      add :seconds, :integer, null: false
    end

    # schedules from before this have no first trains, so they get another name
    # then the daily check does not know the file any more and imports it again
    # the old one stays in use until that is done
    execute "UPDATE schedule_versions SET source_updated_at = source_updated_at || ' without first trains'"
  end

  # takes the table away again, the changed names do no harm
  def down, do: drop(table(:schedule_first_trains))
end
