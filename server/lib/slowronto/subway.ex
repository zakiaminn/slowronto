# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# subway.ex
# Watches the subway feeds and keeps the newest arrivals, delays and line states ready for browsers

defmodule Slowronto.Subway do
  # makes this a long running process
  use GenServer

  # lets us write to the log
  require Logger

  # shorter names for the modules we use
  alias Slowronto.{Feeds, Schedule}
  alias Slowronto.Feeds.Store
  alias Slowronto.Subway.{Board, Delays, History, Trips}

  # look again this often even with no new data, because a line can close or a feed can get old
  @look_again :timer.seconds(30)

  # starts the process
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  # tells the supervisor not to start it when it is turned off, like in the tests
  def child_spec(opts) do
    # the normal settings
    spec = super(opts)
    # swap the start step for one that does nothing
    if Keyword.get(opts, :enabled, true),
      do: spec,
      else: %{spec | start: {Function, :identity, [:ignore]}}
  end

  # the newest answer, anyone can read it without waiting for this process
  def latest(now \\ System.os_time(:second)) do
    # it is kept next to the feeds so it is still there if this process crashes
    case Store.data(:subway_now) do
      # an old one means that something keeps going wrong, so do not show it for hours
      {:ok, board, made_at} ->
        if now - made_at <= Feeds.old_after(), do: board, else: Board.empty()

      # we have not worked it out yet
      :none ->
        Board.empty()
    end
  end

  # runs when the process starts
  @impl true
  def init(_) do
    # ask to hear about new feed data
    Feeds.subscribe()
    # a steady timer, news from other feeds must not push it back
    :timer.send_interval(@look_again, :look_again)
    # do the first one right after starting, so the rest of the server does not wait
    # we remember what the last answer was made from, and that answer
    {:ok, {nil, nil}, {:continue, :work_it_out}}
  end

  # the first one
  @impl true
  def handle_continue(:work_it_out, state), do: work_it_out(state)

  # new trains or new alerts
  @impl true
  def handle_info({:feed_updated, feed}, state) when feed in [:subway_trips, :subway_alerts],
    do: work_it_out(state)

  # the timer went off
  def handle_info(:look_again, state), do: work_it_out(state)
  # news about something else, keep waiting
  def handle_info(_message, state), do: {:noreply, state}

  # builds the newest answer, saves it and tells everyone
  defp work_it_out({old_info, old_board}) do
    # the time now
    now = System.os_time(:second)

    # everything we need
    case collect(now) do
      # the trains, the alerts and the schedule are the same as last time, so the answer is too
      ^old_info ->
        # it is still true now, and browsers only need to know that we are still here
        Store.put_data(:subway_now, old_board, now)
        Feeds.announce(:nothing_new)
        {:noreply, {old_info, old_board}}

      # something is different
      info ->
        # find the delays and build it
        board = info |> Map.merge(measure(info)) |> Board.build(now)
        # save it
        Store.put_data(:subway_now, board, now)
        # LiveUpdates hears this and sends it to browsers
        Feeds.announce(:subway_now)
        {:noreply, {info, board}}
    end
  rescue
    # one bad answer must not stop the site, so write it down and keep the last good one
    # crashing here would start this again at once, crash again, and take everything down
    error ->
      Logger.error("could not work out the subway: #{Exception.message(error)}")
      # browsers have to hear it when the last good one gets too old
      Feeds.announce(:subway_now)
      # try again when there is news, and do not call it the same as before
      {:noreply, {nil, nil}}
  end

  # finds the delays, this also needs the trains from the last few minutes
  defp measure(info) do
    # each line and way to go
    directions = Trips.directions(info.times, info.first_trains, info.reached)
    # how long every short trip takes
    trips = info |> remember(directions) |> History.trips(directions) |> only_seen(info.trips)
    # the parts that are slow or have no trains
    delays = Delays.find(directions, trips, info.alerts, info.names)
    %{measured: trips, delays: delays, slowness: Delays.line_slowness(directions, delays)}
  rescue
    # the next trains can still be fine, so go on without the delays
    error ->
      Logger.error("could not measure the delays: #{Exception.message(error)}")
      # start over, so the bad part cannot get stuck in there
      save_history(History.new())
      %{measured: [], delays: [], slowness: %{}}
  end

  # a line that just lost all its trains could be doing anything, so say nothing about it
  defp only_seen(measured, trips) do
    lines = for %{line: line} <- trips, uniq: true, do: line
    Enum.map(measured, &if(&1.direction.line in lines, do: &1, else: %{&1 | extra: nil}))
  end

  # when the trains are old we know nothing about right now
  defp remember(%{trips_live?: false}, _directions), do: History.new()

  # adds the newest trains to the last few minutes, adding the same ones twice changes nothing
  defp remember(info, directions) do
    # it is kept next to the feeds so a crash does not make us measure for 10 minutes again
    history =
      case Store.data(:subway_history) do
        {:ok, history, _saved_at} -> history
        :none -> History.new()
      end

    history = History.add(history, directions, info.trips, info.made_at)
    save_history(history)
    history
  end

  # keeps it for the next time
  defp save_history(history),
    do: Store.put_data(:subway_history, history, System.os_time(:second))

  # gets everything the board needs
  defp collect(now) do
    # what is normal this hour, or nothing if there is no schedule yet
    normal =
      case Schedule.normal_now(DateTime.from_unix!(now)) do
        {:ok, normal} ->
          normal

        {:error, :no_schedule} ->
          %{
            schedule: nil,
            out_of_date: false,
            lines: [],
            names: %{},
            times: %{},
            first_trains: %{},
            reached: MapSet.new()
          }
      end

    # the newest predictions and when they were made, or none
    {trips, made_at} =
      case Feeds.latest(:subway_trips) do
        {:ok, trips, made_at} -> {trips, made_at}
        :none -> {[], nil}
      end

    # how old the feeds are
    status = Feeds.status(now)

    # put it together
    Map.merge(normal, %{
      trips: trips,
      made_at: made_at,
      trips_live?: status.subway_trips.state == :live,
      # when the alerts are old we do not know if they are still true
      alerts: if(status.subway_alerts.state == :live, do: Feeds.active_alerts(now), else: [])
    })
  end
end
