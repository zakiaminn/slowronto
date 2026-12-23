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
    # add headers that make the page safer
    plug :put_secure_browser_headers
  end

  # all pages at the top of the site
  scope "/", SlowrontoWeb do
    # run the steps above first
    pipe_through :browser

    # the home page
    get "/", PageController, :home
  end
end
