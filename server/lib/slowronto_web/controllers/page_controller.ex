# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# page_controller.ex
# Answers requests for the normal pages

defmodule SlowrontoWeb.PageController do
  # use the shared controller setup
  use SlowrontoWeb, :controller

  # the home page
  def home(conn, _params) do
    # send back home.html.heex
    render(conn, :home)
  end
end
