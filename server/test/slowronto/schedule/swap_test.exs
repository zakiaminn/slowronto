# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# swap_test.exs
# Checks that people can keep reading while a new schedule comes in

defmodule Slowronto.Schedule.SwapTest do
  # this makes its own real database, because the shared test one only allows one user at a time
  use ExUnit.Case

  # shorter names for the modules we use
  alias Slowronto.{Repo, Schedule, ScheduleZip}
  alias Slowronto.Schedule.Importer

  setup do
    # a new database file just for this test, also when two test runs go at the same time
    path =
      Path.join(
        System.tmp_dir!(),
        "slowronto-swap-#{System.pid()}-#{System.unique_integer([:positive])}.db"
      )

    # make the empty file first so the connections do not fight over it
    :ok = Ecto.Adapters.SQLite3.storage_up(database: path)
    # start it with real connections
    db =
      start_supervised!(
        {Repo,
         name: nil, database: path, pool: DBConnection.ConnectionPool, pool_size: 4, log: false}
      )

    # use it in this test
    Repo.put_dynamic_repo(db)
    # make the tables
    Ecto.Migrator.run(Repo, :up, all: true, dynamic_repo: db, log: false)
    # delete the files at the end, SQLite makes two extra ones
    on_exit(fn -> for extra <- ["", "-wal", "-shm"], do: File.rm(path <> extra) end)
    # give the test the database
    {:ok, db: db}
  end

  # keeps asking for the normal times until it is told to stop
  defp read_until_stopped(moment, seen) do
    # ask once
    answer = Schedule.normal_now(moment)

    receive do
      # ask one last time, then hand back everything we saw
      :stop -> [Schedule.normal_now(moment), answer | seen]
    after
      # nobody told us to stop, so ask again
      0 -> read_until_stopped(moment, [answer | seen])
    end
  end

  test "readers always get one whole schedule while new ones come in", %{db: db} do
    # a Wednesday morning
    moment = DateTime.new!(~D[2026-12-23], ~T[08:15:00], "America/Toronto")
    # the first schedule has a 100 second ride
    Importer.import_file(ScheduleZip.make(ride: 100), "v0")
    # make the new files before we start, each with a longer ride
    zips = for number <- 1..10, do: {number, ScheduleZip.make(ride: 100 + number)}

    # three readers that never stop asking
    readers =
      for _ <- 1..3 do
        Task.async(fn ->
          # use the same database
          Repo.put_dynamic_repo(db)
          # start asking
          read_until_stopped(moment, [])
        end)
      end

    # bring in ten new schedules, one after the other
    for {number, zip} <- zips, do: Importer.import_file(zip, "v#{number}")
    # tell the readers to stop
    for reader <- readers, do: send(reader.pid, :stop)
    # collect what each one saw, newest first
    seen = Task.await_many(readers)

    for answers <- seen do
      # the ride times in each answer, oldest first
      rides =
        for {:ok, normal} <- Enum.reverse(answers) do
          # nothing was missing
          assert map_size(normal.times) == 2
          # both pairs come from the same schedule
          assert [ride] =
                   normal.times |> Map.values() |> Enum.map(& &1.ride_seconds) |> Enum.uniq()

          # hand back the ride time
          ride
        end

      # no question ever failed
      assert length(rides) == length(answers)
      # it never went back to an older schedule
      assert rides == Enum.sort(rides)
      # it really did see the schedule change while reading
      assert length(Enum.uniq(rides)) > 1
      # it ended on the newest one
      assert List.last(rides) == 110.0
    end
  end
end
