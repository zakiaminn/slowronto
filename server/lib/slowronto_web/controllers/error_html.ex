# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# error_html.ex
# Makes the error pages people see in a browser

defmodule SlowrontoWeb.ErrorHTML do
  # use the shared HTML setup
  use SlowrontoWeb, :html

  # turns a name like "404.html" into words like "Not Found"
  def render(template, _assigns) do
    # Phoenix already knows the words for each code
    Phoenix.Controller.status_message_from_template(template)
  end
end
