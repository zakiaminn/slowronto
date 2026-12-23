# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# page_controller_test.exs
# Checks that the home page works

defmodule SlowrontoWeb.PageControllerTest do
  # use the shared page setup
  use SlowrontoWeb.ConnCase

  # load the home page
  test "the home page shows the name", %{conn: conn} do
    # ask for the page
    conn = get(conn, ~p"/")
    # it should load and have our name on it
    assert html_response(conn, 200) =~ ~s(<span class="only-heard">Slowronto</span>)
  end

  # nobody logs in, so we should not leave anything in the browser
  test "the home page sets no cookies", %{conn: conn} do
    # ask for the page
    conn = get(conn, ~p"/")
    # there should be no cookie header
    assert get_resp_header(conn, "set-cookie") == []
  end
end
