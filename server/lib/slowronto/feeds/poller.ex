# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# poller.ex
# Asks the TTC for one feed every 30 seconds, there is one of these processes for each feed

defmodule Slowronto.Feeds.Poller do
  # makes this a long running process
  use GenServer

  # lets us write to the log
  require Logger

  # shorter names for the modules we use
  alias Slowronto.{Feeds, Http}
  alias Slowronto.Feeds.{Decoder, Store}

  # how many seconds between downloads
  @every 30
  # the longest we ever wait after errors, in seconds
  @longest 300

  # each process gets the name of its feed as its id, so the supervisor can tell them apart
  def child_spec(feed), do: %{id: feed, start: {__MODULE__, :start_link, [feed]}}

  # starts the process for one feed
  def start_link(feed), do: GenServer.start_link(__MODULE__, feed, name: process_name(feed))

  # the name of the process, like Slowronto.Feeds.Poller.subway_trips
  def process_name(feed), do: Module.concat(__MODULE__, feed)

  # how long to wait after this many errors in a row, it doubles each time up to the limit
  def wait_after(errors), do: min(@every * 2 ** min(errors, 10), @longest)

  # runs when the process starts, or starts again after a crash
  @impl true
  def init(feed) do
    # plan the first download
    plan(first_wait(Store.asked_at(feed), now()))
    # remember which feed this is and how many errors we had in a row
    {:ok, %{feed: feed, errors: 0}}
  end

  # we never asked, so ask right away
  def first_wait(nil, _now), do: 0
  # we crashed and came back, so still keep 30 seconds between downloads
  def first_wait(asked_at, now), do: (asked_at + @every - now) |> max(0) |> min(@every)

  # it is time to download
  @impl true
  def handle_info(:poll, %{feed: feed} = state) do
    # note the time
    asked_at = now()
    # save it first, so we remember it even if we crash
    Store.put_asked_at(feed, asked_at)
    # download it and save it, then count the errors
    errors = feed |> fetch(asked_at) |> save(state)
    # plan the next one, and take off the time this one took
    plan(max(0, asked_at + wait_after(errors) - now()))
    # remember the errors and clean up the memory while we wait
    {:noreply, %{state | errors: errors}, :hibernate}
  end

  # downloads one feed and reads it
  defp fetch(feed, now) do
    # look up the link and what is in it
    %{url: url, kind: kind} = Feeds.settings(feed)
    # do not try again right away, wait up to 15 seconds and leave the bytes alone
    request = Http.request(retry: false, receive_timeout: 15_000, decode_body: false)

    # ask for it
    case Req.get(request, url: url) do
      # we got something, so read it
      {:ok, %{status: 200, body: bytes}} -> Decoder.decode(kind, bytes, now)
      # we got some other answer
      {:ok, %{status: status}} -> {:error, "the feed answered with code #{status}"}
      # we got no answer
      {:error, error} -> {:error, "the feed did not answer: #{Exception.message(error)}"}
    end
  end

  # the feed worked but had nothing in it
  defp save({:ok, [], made_at}, %{feed: feed} = state) do
    # check if that can be true for this feed
    if Feeds.settings(feed).empty_ok do
      # no alerts is a real answer
      save_good([], made_at, state)
    else
      # keep the last good data and say what happened
      Store.put_problem(feed, "the feed was empty")
      # the TTC did answer, so this does not count as an error
      0
    end
  end

  # the feed worked
  defp save({:ok, data, made_at}, state), do: save_good(data, made_at, state)

  # something went wrong
  defp save({:error, problem}, %{feed: feed, errors: errors}) do
    # only log the first error in a row so the log stays short
    if errors == 0, do: Logger.warning("feed #{feed} stopped working: #{problem}")
    # keep the last good data and say what happened
    Store.put_problem(feed, problem)
    # one more error in a row
    errors + 1
  end

  # keeps new data and tells everyone about it
  defp save_good(data, made_at, %{feed: feed, errors: errors}) do
    # say so if it was broken before
    if errors > 0, do: Logger.info("feed #{feed} is working again")
    # keep the data
    Store.put_data(feed, data, made_at)
    # tell everyone who is listening
    Feeds.announce(feed)
    # no errors in a row now
    0
  end

  # sends ourselves a message later
  defp plan(seconds), do: Process.send_after(self(), :poll, seconds * 1000)

  # the time now in seconds since 1970
  defp now, do: System.os_time(:second)
end
