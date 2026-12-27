# Code Created by: Zaki Amin Ahmad
# December 27, 2026
# words.ex
# Says how the subway is doing in the page itself, so people and search engines can read it before the live connection is there
# assets/js/words.ts says the same things in the browser, and test/fixtures/words.json checks that both use the same words

defmodule SlowrontoWeb.Words do
  # lets us write to the log
  require Logger

  # shorter names for the modules we use
  alias Slowronto.{Feeds, Schedule, Subway}
  alias Slowronto.Subway.Delays

  # what we say when we know nothing
  @nothing %{headline: "Waiting for live subway data.", lines: [], others: []}

  # what the page says right now
  def now(now \\ System.os_time(:second)) do
    # the newest answer about the subway
    board = Subway.latest(now)

    # this only reads things that are already in memory, so a crowd of visitors does not slow it down
    say(Schedule.last_map(), %{
      ages: Map.new(Feeds.status(now), fn {feed, status} -> {feed, status.age_seconds} end),
      old_after: Feeds.old_after(),
      alerts: Feeds.active_alerts(now),
      lines: board.lines,
      delays: board.delays,
      smallest_delay: Delays.smallest_minutes()
    })
  rescue
    # the map is more important than these words, so the page has to open without them
    error ->
      Logger.error("could not write the news into the page: #{Exception.message(error)}")
      @nothing
  end

  # turns everything we know into words, map has the stations and tracks or is nil when there is no schedule yet
  def say(map, data) do
    # the delays that are still true, slow parts come from the trains and parts with no service from the alerts
    delays =
      Enum.filter(data.delays, fn delay ->
        live?(data, if(delay.kind == :slow, do: :subway_trips, else: :subway_alerts))
      end)

    # the same data without the old delays
    data = %{data | delays: delays}
    # every line on the map, in order
    lines = if map, do: map.tracks |> Enum.map(&hd/1) |> Enum.uniq() |> Enum.sort(), else: []

    %{
      # the sentence under the name
      headline: headline(data),
      # the list of all lines
      lines: Enum.map(lines, &line(&1, map, data)),
      # the alerts that are not about one of them
      others:
        for(alert <- data.alerts, not Enum.any?(alert.lines, &(&1 in lines)), do: alert.text)
    }
  end

  # one line in the list
  defp line(line, map, data) do
    # what is wrong here, no trains both ways is one problem so it is said once
    wrong =
      data.delays
      |> Enum.filter(&(&1.line == line))
      |> Enum.uniq_by(&if(&1.kind == :no_service, do: Enum.sort([&1.from, &1.to]), else: &1))
      |> Enum.map_join(" ", &delay/1)

    %{
      line: line,
      # its name and both ends
      title: "Line #{line}, #{Enum.join(ends(map, line), " to ")}",
      # how it is doing
      state: if(wrong == "", do: state(data.lines[line], data), else: wrong),
      # what the TTC says about it
      alerts: for(alert <- data.alerts, line in alert.lines, do: alert.text)
    }
  end

  # both ends of a line, those are the stations with only one track
  defp ends(map, line) do
    stations = for [^line, from, to] <- map.tracks, station <- [from, to], do: station
    for({station, 1} <- Enum.frequencies(stations), do: station) |> Enum.sort()
  end

  # says a delay in one plain sentence
  defp delay(%{kind: :no_service} = delay),
    do: "Line #{delay.line} has no service between #{delay.from} and #{delay.to}."

  defp delay(%{minutes: minutes} = delay) do
    "Line #{delay.line} is #{minutes} minute#{if minutes != 1, do: "s"} slower than normal " <>
      "between #{delay.from} and #{delay.to}."
  end

  # there is a delay, the most important one comes first
  defp headline(%{delays: [worst | rest]}) do
    # other lines with a delay only get their name, so it stays one sentence
    case rest |> Enum.map(& &1.line) |> Enum.uniq() |> List.delete(worst.line) |> Enum.sort() do
      [] ->
        delay(worst)

      others ->
        have = if length(others) == 1, do: "has", else: "have"
        "#{String.trim_trailing(delay(worst), ".")}, and #{names(others)} #{have} problems too."
    end
  end

  # there is none, or we do not know, and this never says that all is well when we do not know
  defp headline(data) do
    # how old the trains are
    age = data.ages.subway_trips
    states = Map.values(data.lines)

    # the lines that the TTC says have delays, also when we did not see them ourselves
    warned =
      for %{effect: :significant_delays, lines: lines} <- data.alerts, line <- lines, do: line

    # the lines that we measured and nobody warns about
    fine = for {line, :normal} <- Enum.sort(data.lines), line not in warned, do: line

    cond do
      # this goes first, because at night there are no trains to hear about
      states != [] and Enum.all?(states, &(&1 == :closed)) ->
        "The subway is closed right now."

      # we have not heard anything yet
      age == nil ->
        @nothing.headline

      # the news is too old, that is always more than a minute
      age > data.old_after ->
        "The live subway data is #{div(age, 60)} minutes old, so this is the normal map."

      # without the alerts we could miss that there is no service
      not live?(data, :subway_alerts) ->
        "Subway alerts are not coming in, so we could miss a problem."

      # all we can see is fine
      fine != [] ->
        "No delays over #{data.smallest_delay} minutes on #{names(fine)}."

      # trains, but not enough of them yet
      :running in states ->
        "Trains are running. Still measuring how long they take."

      true ->
        "We cannot see enough trains to know about delays."
    end
  end

  # says how a line without a delay is doing
  defp state(state, data) do
    cond do
      # these come from the schedule and the alerts, so old trains do not matter
      state == :closed ->
        "Closed right now."

      state == :no_service and live?(data, :subway_alerts) ->
        "Some or all of this line has no service."

      # we have not heard anything yet
      state == nil or data.ages.subway_trips == nil ->
        "Waiting for live data."

      # these need fresh news
      state == :normal and live?(data, :subway_trips) ->
        "No delays over #{data.smallest_delay} minutes."

      state in [:running, :slow] and live?(data, :subway_trips) ->
        "Trains are running. Still measuring how long they take."

      true ->
        "No live arrivals, so we cannot tell how it is doing."
    end
  end

  # puts names in a sentence, like "Line 2" or "Lines 1, 2 and 4"
  defp names([line]), do: "Line #{line}"

  defp names(lines) do
    {first, [last]} = Enum.split(lines, -1)
    "Lines #{Enum.join(first, ", ")} and #{last}"
  end

  # true if we have this feed and it is not too old
  defp live?(data, feed), do: data.ages[feed] != nil and data.ages[feed] <= data.old_after
end
