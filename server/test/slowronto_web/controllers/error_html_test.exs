# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# error_html_test.exs
# Checks the error pages

defmodule SlowrontoWeb.ErrorHTMLTest do
  # use the shared page setup
  use SlowrontoWeb.ConnCase

  # an address that does not exist
  test "a missing page says Not Found", %{conn: conn} do
    # ask for a page we do not have
    conn = get(conn, "/no-such-page")
    # it should say so with the right code
    assert html_response(conn, 404) == "Not Found"
  end

  # the page for a crash
  test "a crash says Internal Server Error" do
    # check the words for code 500
    assert SlowrontoWeb.ErrorHTML.render("500.html", %{}) == "Internal Server Error"
  end
end
