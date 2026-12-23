# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# page_html.ex
# Loads the HTML templates used by the page controller

defmodule SlowrontoWeb.PageHTML do
  # use the shared HTML setup
  use SlowrontoWeb, :html

  # turn every template in this folder into a function
  embed_templates "page_html/*"
end
