defmodule Slowronto.Repo do
  use Ecto.Repo,
    otp_app: :slowronto,
    adapter: Ecto.Adapters.SQLite3
end
