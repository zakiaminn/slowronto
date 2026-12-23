# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# service_days.ex
# Works out which trains run on each date, including holidays

defmodule Slowronto.Schedule.ServiceDays do
  # the weekday columns, in the same order Elixir numbers the days
  @weekdays ~w(monday tuesday wednesday thursday friday saturday sunday)

  # gives back a map from each date to its list of services
  # used is the set of services our lines really have
  def build(calendar, exceptions, used) do
    # start with the normal weekly pattern
    weekly =
      for row <- calendar,
          # skip services our lines do not use
          MapSet.member?(used, row["service_id"]),
          # go through every date the row covers
          date <- Date.range(date(row["start_date"]), date(row["end_date"])),
          # keep only the weekdays it runs on
          row[Enum.at(@weekdays, Date.day_of_week(date) - 1)] == "1",
          do: {date, row["service_id"]}

    # the special dates for services our lines use
    special = Enum.filter(exceptions, &MapSet.member?(used, &1["service_id"]))
    # type 1 means the service was added on that date
    added =
      for %{"exception_type" => "1"} = row <- special, do: {date(row["date"]), row["service_id"]}

    # type 2 means it was removed on that date
    removed =
      for %{"exception_type" => "2"} = row <- special, do: {date(row["date"]), row["service_id"]}

    # put the added ones in
    (weekly ++ added)
    # make sure nothing is listed twice
    |> Enum.uniq()
    # take the removed ones out
    |> Kernel.--(removed)
    # collect the services under each date
    |> Enum.group_by(fn {date, _service} -> date end, fn {_date, service} -> service end)
    # sort them so the same services always look the same
    |> Map.new(fn {date, services} -> {date, Enum.sort(services)} end)
  end

  # a short name for a day with these services, like "1" or "1+7"
  def day_type(services), do: Enum.join(services, "+")

  # turns "20261225" into a date
  defp date(<<year::binary-size(4), month::binary-size(2), day::binary-size(2)>>) do
    # put dashes in and let Elixir read it
    Date.from_iso8601!("#{year}-#{month}-#{day}")
  end
end
