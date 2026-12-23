# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# decoder.ex
# Turns the raw bytes of a feed into simple lists, without the parts we cannot trust

defmodule Slowronto.Feeds.Decoder do
  # a shorter name for the feed format
  alias Slowronto.Feeds.Messages.FeedMessage

  # predictions more than this many seconds in the past are thrown out
  @too_old 120
  # a feed made more than this many seconds in the future is broken, less can be a clock that is a bit off
  @too_new 120
  # the number for a cancelled trip
  @cancelled 3
  # the number for a skipped stop
  @skipped 1
  # the names for each kind of alert, by number
  @effects %{
    1 => :no_service,
    2 => :reduced_service,
    3 => :significant_delays,
    4 => :detour,
    5 => :additional_service,
    6 => :modified_service,
    9 => :stop_moved,
    11 => :accessibility_issue
  }

  # reads a feed, kind is :trips, :vehicles or :alerts
  # gives back the list and the time the feed says it was made
  def decode(kind, bytes, now) do
    # read the bytes
    case FeedMessage.decode(bytes) do
      # this would look like fresh news for a long time, even after the feed stops
      %{header: %{timestamp: made_at}} when is_integer(made_at) and made_at > now + @too_new ->
        {:error, "the feed was made in the future"}

      # a real feed always says when it was made
      %{header: %{timestamp: made_at}} = message when is_integer(made_at) and made_at > 0 ->
        # leave out things the feed says to ignore
        entities = Enum.reject(message.entity, & &1.is_deleted)
        # turn them into our own simple lists
        {:ok, read(kind, entities, now), made_at}

      # anything else is not a feed
      _ ->
        {:error, "the answer was not a feed"}
    end
  rescue
    # the bytes made no sense, for example an error page
    _ -> {:error, "the answer could not be read"}
  end

  # predicted arrivals, one item for each train
  defp read(:trips, entities, now) do
    for %{trip_update: %{trip: trip} = update} <- entities,
        # leave out cancelled trips
        trip.schedule_relationship != @cancelled,
        # leave out trains with no good predictions left
        (stops = read_stops(update.stop_time_update, now)) != [] do
      # keep the trip, the line, the vehicle and its stops
      %{
        trip_id: trip.trip_id,
        line: trip.route_id,
        vehicle_id: update.vehicle && update.vehicle.id,
        stops: stops
      }
    end
  end

  # where vehicles are, one item for each vehicle
  defp read(:vehicles, entities, _now) do
    # skip any that do not say where they are
    for %{vehicle: %{position: %{latitude: lat, longitude: lon} = position} = vehicle} <- entities,
        # or that are far away from Toronto, this also leaves out places that are not a number
        lat > 43 and lat < 45 and lon > -81 and lon < -78 do
      # keep who it is, where it is and when it was there
      %{
        vehicle_id: vehicle.vehicle && vehicle.vehicle.id,
        # these two are empty when the vehicle is not on a trip
        trip_id: vehicle.trip && vehicle.trip.trip_id,
        line: vehicle.trip && vehicle.trip.route_id,
        lat: lat,
        lon: lon,
        bearing: position.bearing,
        seen_at: vehicle.timestamp
      }
    end
  end

  # alerts, one item for each alert
  defp read(:alerts, entities, _now) do
    for %{id: id, alert: %{} = alert} <- entities do
      # keep what it says, what it is about and when it is active
      %{
        id: id,
        effect: Map.get(@effects, alert.effect, :other),
        text: text(alert.header_text),
        lines: ids(alert.informed_entity, :route_id),
        stops: ids(alert.informed_entity, :stop_id),
        periods: for(period <- alert.active_period, do: {period.start, period.end})
      }
    end
  end

  # keeps only the stops we can trust
  defp read_stops(updates, now) do
    updates
    # leave out stops the train will skip
    |> Enum.reject(&(&1.schedule_relationship == @skipped))
    # keep the platform, the place in the trip and the time
    |> Enum.map(&%{stop_id: &1.stop_id, order: &1.stop_sequence, time: time(&1)})
    # leave out stops with no time, and times too far in the past
    |> Enum.filter(&(&1.time && &1.time >= now - @too_old))
    # some trains have the same platform twice, and the later time is the one that fits the others
    |> Enum.sort_by(& &1.time, :desc)
    |> Enum.uniq_by(& &1.stop_id)
    # that put them backwards
    |> Enum.reverse()
  end

  # use the arrival time if there is one
  defp time(%{arrival: %{time: time}}) when is_integer(time) and time > 0, do: time
  # some stops only have a departure time
  defp time(%{departure: %{time: time}}) when is_integer(time) and time > 0, do: time
  # some have nothing
  defp time(_stop), do: nil

  # an alert with no words
  defp text(nil), do: ""

  # picks the English words, or the first ones if there is no English
  defp text(%{translation: words}) do
    # look for English
    english = Enum.find(words, List.first(words), &(&1.language == "en"))
    # hand back just the text
    if english, do: english.text, else: ""
  end

  # collects one kind of id without repeats or blanks
  defp ids(entities, field) do
    for(%{^field => id} <- entities, id not in [nil, ""], do: id) |> Enum.uniq()
  end
end
