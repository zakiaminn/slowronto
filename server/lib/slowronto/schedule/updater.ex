# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# updater.ex
# Looks for a new schedule when the server starts and then once a day

defmodule Slowronto.Schedule.Updater do
  # makes this a long running process
  use GenServer

  # lets us write to the log
  require Logger

  # shorter names for the modules we use
  alias Slowronto.Schedule
  alias Slowronto.Schedule.{Importer, Source}

  # wait a day after a good check
  @day :timer.hours(24)
  # wait an hour after a bad one
  @retry :timer.hours(1)

  # starts the process, or does nothing when it is turned off
  def start_link(opts) do
    # tests turn it off
    if Keyword.get(opts, :enabled, true) do
      # start it with a name so there is only one
      GenServer.start_link(__MODULE__, nil, name: Keyword.get(opts, :name, __MODULE__))
    else
      # tell the supervisor there is nothing to run
      :ignore
    end
  end

  # looks for a new schedule and imports it if we do not have it
  def check do
    # ask for the newest file, and pass any error straight back
    with {:ok, latest} <- Source.latest() do
      # see if we already have it
      if Schedule.imported?(latest.updated_at), do: {:ok, :no_change}, else: fetch(latest)
    end
  end

  # downloads the file and imports it
  defp fetch(latest) do
    # a temporary place for the zip
    path = Path.join(System.tmp_dir!(), "slowronto-schedule-#{System.pid()}.zip")

    try do
      # download it, and pass any error straight back
      with :ok <- Source.download(latest.url, path) do
        # turn it into database rows
        {:ok, Importer.import_file(path, latest.updated_at)}
      end
    after
      # delete the zip even if the import crashed
      File.rm(path)
    end
  end

  # runs when the process starts
  @impl true
  def init(_) do
    # do the first check right after starting, the state is the job that is running
    {:ok, nil, {:continue, :check}}
  end

  # the first check
  @impl true
  def handle_continue(:check, _job), do: {:noreply, start_check()}

  # it is time for another check
  @impl true
  def handle_info(:check, _job), do: {:noreply, start_check()}

  # the job finished and sent us its answer
  def handle_info({job, answer}, job) do
    # we have the answer, so stop watching the job
    Process.demonitor(job, [:flush])
    # write down what happened and plan the next check
    answer |> report() |> check_again_in()
    # no job is running now
    {:noreply, nil}
  end

  # the job crashed, but this process is fine
  def handle_info({:DOWN, job, :process, _pid, reason}, job) do
    # write down why and plan another try
    {:error, "crashed: #{Exception.format_exit(reason)}"} |> report() |> check_again_in()
    # no job is running now
    {:noreply, nil}
  end

  # runs the check as its own job, so a crash or a big file cannot hurt this process
  defp start_check do
    # start it and keep its id
    Task.Supervisor.async_nolink(Slowronto.TaskSupervisor, &check/0).ref
  end

  # nothing new
  defp report({:ok, :no_change}) do
    # say so
    Logger.info("schedule check: we already have the newest one")
    # look again tomorrow
    @day
  end

  # we have a new schedule
  defp report({:ok, version}) do
    # say which dates it covers
    Logger.info("schedule check: imported #{version.starts_on} to #{version.ends_on}")
    # look again tomorrow
    @day
  end

  # something went wrong
  defp report({:error, reason}) do
    # say what, the old schedule is still in use
    Logger.error("schedule check failed, keeping the old one: #{reason}")
    # try again sooner
    @retry
  end

  # sends ourselves a message later
  defp check_again_in(wait), do: Process.send_after(self(), :check, wait)
end
