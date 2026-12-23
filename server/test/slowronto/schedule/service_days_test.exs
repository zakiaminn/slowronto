# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# service_days_test.exs
# Checks which services run on each date

defmodule Slowronto.Schedule.ServiceDaysTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # a shorter name for the module we test
  alias Slowronto.Schedule.ServiceDays

  # makes one calendar row from the days it runs
  defp row(service, days) do
    # the day names
    names = ~w(monday tuesday wednesday thursday friday saturday sunday)
    # 1 for days it runs and 0 for the others
    names
    |> Map.new(&{&1, if(&1 in days, do: "1", else: "0")})
    # add the service and one week of dates
    |> Map.merge(%{"service_id" => service, "start_date" => "20261221", "end_date" => "20261227"})
  end

  test "follows the week and the special dates" do
    # weekdays, Saturdays, and a holiday service that is never on by itself
    calendar = [
      row("1", ~w(monday tuesday wednesday thursday friday)),
      row("2", ["saturday"]),
      row("7", [])
    ]

    # Christmas swaps service 1 for service 7
    exceptions = [
      %{"service_id" => "7", "date" => "20261225", "exception_type" => "1"},
      %{"service_id" => "1", "date" => "20261225", "exception_type" => "2"}
    ]

    # work it out
    days = ServiceDays.build(calendar, exceptions, MapSet.new(["1", "2", "7"]))

    # a normal Thursday
    assert days[~D[2026-12-24]] == ["1"]
    # Christmas
    assert days[~D[2026-12-25]] == ["7"]
    # Saturday
    assert days[~D[2026-12-26]] == ["2"]
    # nothing runs on Sunday in this example
    refute Map.has_key?(days, ~D[2026-12-27])
  end

  test "ignores services our lines do not use" do
    # service 9 is only for buses
    calendar = [row("1", ["monday"]), row("9", ["monday", "tuesday"])]
    # only Monday is left
    assert ServiceDays.build(calendar, [], MapSet.new(["1"])) == %{~D[2026-12-21] => ["1"]}
  end
end
