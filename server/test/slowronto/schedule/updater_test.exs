# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# updater_test.exs
# Checks the daily look for a new schedule, with made-up answers instead of the web

defmodule Slowronto.Schedule.UpdaterTest do
  # use the shared database setup
  use Slowronto.DataCase

  # lets us catch log messages
  import ExUnit.CaptureLog

  # shorter names for the modules we use
  alias Slowronto.ScheduleZip
  alias Slowronto.Schedule.{Source, Updater, Version}

  # let every process use the made-up answers
  setup {Req.Test, :set_req_test_to_shared}

  # answers like Toronto Open Data, with this change time and this zip
  defp pretend(updated_at, zip) do
    # remember who the test is
    test = self()

    Req.Test.stub(Source, fn conn ->
      case conn.request_path do
        # the list of files
        "/api/3/action/package_show" ->
          Req.Test.json(conn, %{
            result: %{
              resources: [
                %{
                  format: "ZIP",
                  url: "https://example.test/schedule.zip",
                  last_modified: updated_at
                }
              ]
            }
          })

        # the file itself
        "/schedule.zip" ->
          # tell the test it was downloaded
          send(test, :downloaded)
          # send the bytes
          Plug.Conn.send_resp(conn, 200, File.read!(zip))
      end
    end)
  end

  test "imports a new schedule once" do
    # there is a file
    pretend("2026-12-22T17:02:39", ScheduleZip.make())

    # the first look imports it
    assert {:ok, %Version{starts_on: ~D[2026-12-20], ends_on: ~D[2027-01-02]}} = Updater.check()
    assert_received :downloaded

    # the second look sees it is the same and downloads nothing
    assert Updater.check() == {:ok, :no_change}
    refute_received :downloaded
  end

  test "imports again when the file changes" do
    # the first file
    pretend("2026-12-22T17:02:39", ScheduleZip.make())
    assert {:ok, %Version{}} = Updater.check()

    # the city puts up a new one
    pretend("2026-12-30T09:00:00", ScheduleZip.make(first: "20270103", last: "20270213"))
    assert {:ok, %Version{starts_on: ~D[2027-01-03]}} = Updater.check()

    # we have both
    assert Repo.aggregate(Version, :count) == 2
  end

  test "says what went wrong when the city's site is down" do
    # every answer is an error
    Req.Test.stub(Source, &Plug.Conn.send_resp(&1, 503, "down"))
    # we get a reason and not a crash
    assert Updater.check() == {:error, "schedule list answered with code 503"}
  end

  test "a file that crashes the import does not stop the updater" do
    # this zip is not a zip
    bad = ScheduleZip.make()
    File.write!(bad, "not a zip")
    pretend("2026-12-22T17:02:39", bad)

    # start the updater and catch what it logs
    log =
      capture_log(fn ->
        # it checks as soon as it starts
        updater = start_supervised!({Updater, name: :test_updater})
        # wait for the bad import to be over
        wait_until(fn -> :sys.get_state(updater) == nil end)
        # it is still the same process
        assert Process.whereis(:test_updater) == updater

        # now the city fixes the file
        pretend("2026-12-22T18:00:00", ScheduleZip.make())
        # ask it to look again
        send(updater, :check)
        # wait for the good import
        wait_until(fn -> Repo.aggregate(Version, :count) == 1 end)
        # let it finish before the test ends
        wait_until(fn -> :sys.get_state(updater) == nil end)
      end)

    # it told us about the bad file
    assert log =~ "schedule check failed, keeping the old one"
  end

  # tries again every 10 milliseconds, for up to 2 seconds
  defp wait_until(check, tries \\ 200) do
    cond do
      # it happened
      check.() -> :ok
      # we waited long enough
      tries == 0 -> flunk("waited too long")
      # wait a little and try again
      true -> Process.sleep(10) && wait_until(check, tries - 1)
    end
  end
end
