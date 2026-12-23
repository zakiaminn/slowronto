# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# error_json.ex
# Makes the error answers for code that asks for JSON

defmodule SlowrontoWeb.ErrorJSON do
  # turns a name like "404.json" into a small JSON answer
  def render(template, _assigns) do
    # put the words for the code inside the answer
    %{errors: %{detail: Phoenix.Controller.status_message_from_template(template)}}
  end
end
