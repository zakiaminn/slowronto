# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# subway.ex
# Watches the subway feeds and keeps the newest arrivals and line states ready for browsers

defmodule Slowronto.Subway do
  # makes this a long running process
  use GenServer

  # lets us write to the log
  require Logger

  # shorter names for the modules we use
  alias Slowronto.{Feeds, Schedule}
  alias Slowronto.Feeds.Store
  alias Slowronto.Subway.Board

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
  def latest do
    # it is kept next to the feeds so it is still there if this process crashes
    case Store.data(:subway_now) do
      # we have one
      {:ok, board, _made_at} -> board
      # we have not worked it out yet
      :none -> Board.empty()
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
    {:ok, nil, {:continue, :work_it_out}}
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
  defp work_it_out(state) do
    # the time now
    now = System.os_time(:second)
    # build it
    board = Board.build(collect(now), now)
    # save it
    Store.put_data(:subway_now, board, now)
    # LiveUpdates hears this and sends it to browsers
    Feeds.announce(:subway_now)
    # wait for news
    {:noreply, state}
  rescue
    # one bad answer must not stop the site, so write it down and keep the last good one
    # crashing here would start this again at once, crash again, and take everything down
    error ->
      Logger.error("could not work out the subway: #{Exception.message(error)}")
      # try again when there is news
      {:noreply, state}
  end

  # gets everything the board needs
  defp collect(now) do
    # what is normal this hour, or nothing if there is no schedule yet
    {lines, times} =
      case Schedule.normal_now(DateTime.from_unix!(now)) do
        {:ok, normal} -> {Schedule.lines(normal.version_id), normal.times}
        {:error, :no_schedule} -> {[], %{}}
      end

    # the newest predictions, or none
    trips =
      case Feeds.latest(:subway_trips) do
        {:ok, trips, _made_at} -> trips
        :none -> []
      end

    # put it together
    %{
      trips: trips,
      trips_live?: Feeds.status(now).subway_trips.state == :live,
      alerts: Feeds.active_alerts(now),
      lines: lines,
      times: times
    }
  end
end
