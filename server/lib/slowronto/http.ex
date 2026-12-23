# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# http.ex
# The settings shared by everything that downloads from the web

defmodule Slowronto.Http do
  # tells the TTC and the city who is asking, some of their sites block unnamed programs
  @user_agent "Slowronto/0.1 (student transit map project)"

  # makes a request with our settings plus any extra ones
  def request(options \\ []) do
    # say who we are
    [headers: [user_agent: @user_agent]]
    # add the extra settings
    |> Keyword.merge(options)
    # tests add their own settings here so they never use the web
    |> Keyword.merge(Application.get_env(:slowronto, :http, []))
    # build the request
    |> Req.new()
  end
end
