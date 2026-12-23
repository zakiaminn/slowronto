# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# repo_test.exs
# Checks that the server can talk to SQLite

defmodule Slowronto.RepoTest do
  # use the shared database setup
  use Slowronto.DataCase

  # ask the database a very simple question
  test "the database answers" do
    # the answer should be one row with a 1 in it
    assert Repo.query!("SELECT 1").rows == [[1]]
  end
end
