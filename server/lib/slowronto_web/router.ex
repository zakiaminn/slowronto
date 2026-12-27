# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# router.ex
# Decides which code answers each web address

defmodule SlowrontoWeb.Router do
  # use the shared router setup
  use SlowrontoWeb, :router

  # steps for normal web pages, there are no cookies because nobody logs in
  pipeline :browser do
    # only answer with HTML
    plug :accepts, ["html"]
    # wrap every page in the root layout
    plug :put_root_layout, html: {SlowrontoWeb.Layouts, :root}
  end

  # steps for data the browser code asks for
  pipeline :data do
    # only answer with JSON
    plug :accepts, ["json"]
  end

  # data for the browser code
  scope "/", SlowrontoWeb do
    # run the steps above first
    pipe_through :data

    # the stations and tracks
    get "/map.json", MapController, :show
  end

  # files for search engines, they ask for these in many ways so there are no steps before them
  scope "/", SlowrontoWeb do
    # what they may read
    get "/robots.txt", CrawlerController, :robots
    # the list of pages
    get "/sitemap.xml", CrawlerController, :sitemap
  end

  # all pages at the top of the site
  scope "/", SlowrontoWeb do
    # run the steps above first
    pipe_through :browser

    # the home page
    get "/", PageController, :home
    # how we measure delays
    get "/how-it-works", PageController, :how
  end
end
