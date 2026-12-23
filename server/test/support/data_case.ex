# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# data_case.ex
# Shared setup for tests that use the database

defmodule Slowronto.DataCase do
  # lets other tests build on this one
  use ExUnit.CaseTemplate

  # added to every test file that uses this
  using do
    quote do
      # lets tests write Repo instead of the full name
      alias Slowronto.Repo
    end
  end

  # runs before each test
  setup tags do
    # get a clean database connection
    Slowronto.DataCase.setup_sandbox(tags)
    # say it worked
    :ok
  end

  # gives the test a connection that undoes its changes at the end
  def setup_sandbox(tags) do
    # start the connection, shared unless the test runs beside others
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Slowronto.Repo, shared: not tags[:async])
    # forget the parts of the schedule from the test before
    :persistent_term.erase(Slowronto.Schedule)
    # give it back when the test ends
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end
end
