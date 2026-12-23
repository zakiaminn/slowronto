defmodule SlowrontoWeb.ErrorJSONTest do
  use SlowrontoWeb.ConnCase, async: true

  test "renders 404" do
    assert SlowrontoWeb.ErrorJSON.render("404.json", %{}) == %{errors: %{detail: "Not Found"}}
  end

  test "renders 500" do
    assert SlowrontoWeb.ErrorJSON.render("500.json", %{}) ==
             %{errors: %{detail: "Internal Server Error"}}
  end
end
