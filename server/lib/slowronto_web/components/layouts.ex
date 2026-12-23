# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# layouts.ex
# Loads the HTML that wraps around every page

defmodule SlowrontoWeb.Layouts do
  # use the shared HTML setup
  use SlowrontoWeb, :html

  # turn every template in the layouts folder into a function
  embed_templates "layouts/*"
end
