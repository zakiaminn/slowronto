# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# page_controller.ex
# Answers requests for the normal pages

defmodule SlowrontoWeb.PageController do
  # use the shared controller setup
  use SlowrontoWeb, :controller

  # a shorter name for the module that says how the subway is doing
  alias SlowrontoWeb.Words

  # what a demo says until the browser code plays it, real news next to a made-up delay would be confusing
  @demo_news %{headline: "Loading the map", lines: [], others: []}

  # says what the site is to people who never heard of it
  @title "Slowronto: a live map of Toronto subway delays"
  @description "See how slow the Toronto subway is right now. On this live map distance is travel time, " <>
                 "so the city swells around delays. Made with live TTC data."

  # the home page
  def home(conn, _params) do
    demo? = demo?(conn)

    conn
    # root.html.heex tells search engines to leave a demo out
    |> assign(:demo?, demo?)
    # the name on the browser tab, search engines show it too
    |> assign(:title, if(demo?, do: "A made-up delay on Slowronto", else: @title))
    # what search engines and chat apps show under the name
    |> assign(:description, @description)
    # the one address of this page, without the extra parts that some links have
    |> assign(:address, url(~p"/"))
    # how the subway is doing right now
    |> assign(:news, if(demo?, do: @demo_news, else: Words.now()))
    # that is old in a few minutes, so browsers must not keep the page and show it again tomorrow
    |> put_resp_header("cache-control", "no-store")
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
