# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# test_helper.exs
# Runs once before all the tests

# start the test tool
ExUnit.start()
# each test has to ask for its own database connection
Ecto.Adapters.SQL.Sandbox.mode(Slowronto.Repo, :manual)
