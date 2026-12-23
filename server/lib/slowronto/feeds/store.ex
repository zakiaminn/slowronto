# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# store.ex
# Keeps the last good data from each feed in memory, so it is still there when a feed process crashes

defmodule Slowronto.Feeds.Store do
  # makes this a long running process, its only job is to own the table
  use GenServer

  # starts the process
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  # runs when the process starts
  @impl true
  def init(_) do
    # make a table in memory that every process can read and the feeds can write to
    :ets.new(__MODULE__, [:named_table, :public, read_concurrency: true])
    # there is nothing else to remember
    {:ok, nil}
  end

  # saves good data and clears any old problem, all in one step
  def put_data(feed, data, made_at) do
    # the time is also saved alone so checking the age does not copy all the data
    :ets.insert(__MODULE__, [
      {{feed, :data}, data, made_at},
      {{feed, :made_at}, made_at},
      {{feed, :problem}, nil}
    ])
  end

  # saves what went wrong and leaves the good data alone
  def put_problem(feed, problem), do: :ets.insert(__MODULE__, {{feed, :problem}, problem})

  # saves when we last asked the TTC for this feed
  def put_asked_at(feed, time), do: :ets.insert(__MODULE__, {{feed, :asked_at}, time})

  # gives back the last good data and when it was made
  def data(feed) do
    # look it up
    case :ets.lookup(__MODULE__, {feed, :data}) do
      # we have some
      [{_key, data, made_at}] -> {:ok, data, made_at}
      # we never got any
      [] -> :none
    end
  end

  # when the last good data was made, or nil
  def made_at(feed), do: value({feed, :made_at})
  # what went wrong last time, or nil
  def problem(feed), do: value({feed, :problem})
  # when we last asked for this feed, or nil
  def asked_at(feed), do: value({feed, :asked_at})

  # looks up one small value
  defp value(key), do: :ets.lookup_element(__MODULE__, key, 2, nil)
end
