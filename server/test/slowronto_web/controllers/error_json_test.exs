# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# error_json_test.exs
# Checks the JSON error answers

defmodule SlowrontoWeb.ErrorJSONTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # the answer for a missing page
  test "a missing page says Not Found" do
    # check the words for code 404
    assert SlowrontoWeb.ErrorJSON.render("404.json", %{}) == %{errors: %{detail: "Not Found"}}
  end

  # the answer for a crash
  test "a crash says Internal Server Error" do
    # check the words for code 500
    assert SlowrontoWeb.ErrorJSON.render("500.json", %{}) ==
             %{errors: %{detail: "Internal Server Error"}}
  end
end
