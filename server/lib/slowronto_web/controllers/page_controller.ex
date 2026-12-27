# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# page_controller.ex
# Answers requests for the normal pages

defmodule SlowrontoWeb.PageController do
  # use the shared controller setup
  use SlowrontoWeb, :controller

  # the home page
  def home(conn, _params) do
    conn
    # root.html.heex tells search engines to leave a demo out
    |> assign(:demo?, demo?(conn))
    # the one address of this page, without the extra parts that some links have
    |> assign(:address, url(~p"/"))
    # send back home.html.heex
    |> render(:home)
  end

  # true if the address asks for a made-up delay, like /?demo=line1
  # demo.ts decides what it shows, here any demo counts, because made-up news must never be in search results
  defp demo?(conn) do
    # read the part of the address after the question mark
    Map.has_key?(fetch_query_params(conn).query_params, "demo")
  rescue
    # we cannot read it, but the browser could still find a demo in there, so play it safe
    Plug.Conn.InvalidQueryError -> true
  end
end
