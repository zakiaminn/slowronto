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

  test "the icons and the preview picture are really there", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200)
    # every icon in the page, and the one browsers ask for by themselves
    icons = Regex.scan(~r/<link rel="(?:icon|apple-touch-icon)"[^>]* href="([^"]+)"/, page)
    paths = ["/favicon.ico" | for([_, path] <- icons, do: path)]
    assert length(paths) >= 4
    for path <- paths, do: assert(conn |> get(path) |> response(200) != "", path)

    # other sites need the full address of the picture
    [_, address] = Regex.run(~r/<meta property="og:image" content="([^"]+)"/, page)
    assert String.starts_with?(address, SlowrontoWeb.Endpoint.url() <> "/images/")
    # the size we say is the real one, it is in the jpg after these bytes
    jpg = conn |> get(URI.parse(address).path) |> response(200)
    [_, size] = :binary.split(jpg, <<0xFF, 0xC0, 0, 17, 8>>)
    <<height::16, width::16, _::binary>> = size
    assert page =~ ~s(<meta property="og:image:width" content="#{width}")
    assert page =~ ~s(<meta property="og:image:height" content="#{height}")
  end

  test "links to the site say what it is", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200)
    # search engines and chat apps read these
    for name <- ~w(description twitter:card), do: assert(page =~ ~s(<meta name="#{name}"))
    for name <- ~w(og:title og:description og:url og:image:alt), do: assert(page =~ ~s("#{name}"))
    # the picture shows a made-up delay, so its words have to say so
    assert page =~ ~r/og:image:alt" content="[^"]*made up/
  end

  # nobody logs in, so we should not leave anything in the browser
  test "the home page sets no cookies", %{conn: conn} do
    # ask for the page
    conn = get(conn, ~p"/")
    # there should be no cookie header
    assert get_resp_header(conn, "set-cookie") == []
  end
end
