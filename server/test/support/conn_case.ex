# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# conn_case.ex
# Shared setup for tests that load pages

defmodule SlowrontoWeb.ConnCase do
  # lets other tests build on this one
  use ExUnit.CaseTemplate

  # added to every test file that uses this
  using do
    quote do
      # the web server the tests talk to
      @endpoint SlowrontoWeb.Endpoint

      # checks our links when compiling
      use SlowrontoWeb, :verified_routes

      # tools for working with a web request
      import Plug.Conn
      # tools for making test requests
      import Phoenix.ConnTest
    end
  end

  # runs before each test
  setup tags do
    # get a clean database connection
    Slowronto.DataCase.setup_sandbox(tags)
    # give the test an empty request to start from
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
