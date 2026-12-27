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

  test "search engines leave the made-up delay out", %{conn: conn} do
    # the demo, the same one written in another way, one we do not have, and two that are hard to read
    for query <- [
          "demo=line1",
          "%64emo=line1",
          "demo=nonsense",
          "a=%&demo=line1",
          "a=%ff&demo=line1"
        ] do
      page = conn |> get("/?" <> query) |> html_response(200)
      assert page =~ ~s(<meta name="robots" content="noindex">), query
      # a real address next to it would say the opposite
      refute page =~ ~s(rel="canonical"), query
    end

    # they can only read that when robots.txt lets them in
    refute conn |> get("/robots.txt") |> response(200) =~ ~r/^disallow: *\S/im
  end

  test "the real page has one address, also when a link has extra parts", %{conn: conn} do
    # the full address with the name of the site
    address = SlowrontoWeb.Endpoint.url() <> "/"

    # the normal one, one from a chat app, one with an empty question mark, and one that only looks like a demo
    for link <- ["/", "/?utm_source=chat", "/?", "/?q=demo"] do
      page = conn |> get(link) |> html_response(200)
      # it is there once
      assert Regex.scan(~r/<link rel="canonical" href="([^"]+)"/, page, capture: :all_but_first) ==
               [[address]],
             link

      # and nothing keeps the page out of search results
      refute page =~ "noindex", link
    end
  end

  # nobody logs in, so we should not leave anything in the browser
  test "the home page sets no cookies", %{conn: conn} do
    # ask for the page
    conn = get(conn, ~p"/")
    # there should be no cookie header
    assert get_resp_header(conn, "set-cookie") == []
  end
end
