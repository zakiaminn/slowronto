# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# repo.ex
# The one place the server talks to the database

defmodule Slowronto.Repo do
  # make this a database module that uses SQLite
  use Ecto.Repo,
    otp_app: :slowronto,
    adapter: Ecto.Adapters.SQLite3
end
