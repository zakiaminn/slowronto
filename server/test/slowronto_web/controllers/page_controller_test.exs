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

  test "search results say what the site is", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200)
    # the title has the name and what people look for
    [_, title] = Regex.run(~r/<title>([^<]+)</, page)
    assert title =~ "Slowronto"
    assert title =~ "Toronto subway delays"
    # longer ones get cut off on phones
    assert String.length(title) <= 60
    # chat apps and search engines get the same description, and it fits too
    [_, description] = Regex.run(~r/<meta name="description" content="([^"]+)"/, page)
    assert page =~ ~s(<meta property="og:description" content="#{description}")
    assert String.length(description) in 70..160
    # the tab of a demo says that it is made up
    assert conn |> get("/?demo=line1") |> html_response(200) =~ ~r/<title>[^<]*made-up/
  end

  test "search engines get the name of the site and nothing that is not true", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200)
    # there is one block, and it is real JSON
    assert [[json]] =
             Regex.scan(~r/<script type="application\/ld\+json">(.*?)<\/script>/s, page,
               capture: :all_but_first
             )

    # exactly these facts, so nobody adds stars or reviews that we do not have
    assert Jason.decode!(json) == %{
             "@context" => "https://schema.org",
             "@type" => "WebSite",
             "name" => "Slowronto",
             "alternateName" => SlowrontoWeb.Endpoint.host(),
             "url" => SlowrontoWeb.Endpoint.url() <> "/"
           }

    # the same name in the other places where Google looks for it
    assert page =~ ~s(<meta property="og:site_name" content="Slowronto")
    # a demo does not need it
    refute conn |> get("/?demo=line1") |> html_response(200) =~ "ld+json"
  end

  test "the icons keep the same address when the pictures change", %{conn: conn} do
    files = ~w(/images/favicon.svg /images/apple-touch-icon.png /images/preview.jpg)

    # act like the real site, where ~p adds a code that changes with every new picture
    for file <- files do
      key = {:__phoenix_static__, file}
      new = String.replace(file, ".", "-c0de.")
      Phoenix.Config.cache(SlowrontoWeb.Endpoint, key, fn _ -> {:cache, {new, nil}} end)
      on_exit(fn -> :ets.delete(SlowrontoWeb.Endpoint, key) end)
    end

    page = conn |> get(~p"/") |> html_response(200)

    # the preview has the code, so chat apps get the new one, and this shows that the part above works
    assert page =~ "/images/preview-c0de.jpg"
    # the icons do not have it
    icons = Regex.scan(~r/<link rel="(?:icon|apple-touch-icon)"[^>]* href="([^"]+)"/, page)

    assert for([_, path] <- icons, do: path) ==
             ~w(/favicon.ico /images/favicon.svg /images/apple-touch-icon.png)
  end

  test "the page about how we measure uses the numbers and words of the site", %{conn: conn} do
    page = conn |> get(~p"/how-it-works") |> html_response(200)
    # the numbers in the code that measures
    assert page =~ "at least #{Slowronto.Subway.Delays.smallest_minutes()} minutes longer"
    assert page =~ "about #{Slowronto.Subway.Trips.ride_minutes()} minutes"
    assert page =~ "the last #{Slowronto.Subway.Trips.memory_minutes()} minutes"

    # every short word it explains is one that the browser code really says
    [_, list] = Regex.run(~r/<dl>(.*)<\/dl>/s, page)
    [_long | short] = Regex.scan(~r/<dt>([^<]*)</, list, capture: :all_but_first)
    browser = File.read!(Path.join(__DIR__, "../../../assets/js/words.ts"))
    assert length(short) == 5
    for [word] <- short, do: assert(browser =~ ~s(["#{word}"), word)
  end

  test "the page about how we measure is there for people who come from a search", %{conn: conn} do
    page = conn |> get(~p"/how-it-works") |> html_response(200)
    # one real heading, and the way to the map
    assert [[heading]] = Regex.scan(~r/<h1>([^<]+)</, page, capture: :all_but_first)
    assert heading =~ "How Slowronto measures subway delays"
    assert page =~ ~s(<a href="/">)
    # the example looks like news, so nobody may quote it
    assert page =~ ~r/<div data-nosnippet>\s*<p>\s*For example, "14 minutes slower/
    # it is only words, so it works without any code
    refute page =~ "<script"
    # its title and description are its own and not the ones of the map
    home = conn |> get(~p"/") |> html_response(200)

    for part <- [~r/<title>([^<]+)</, ~r/<meta name="description" content="([^"]+)"/] do
      [_, here] = Regex.run(part, page)
      [_, there] = Regex.run(part, home)
      assert here != there
      assert String.length(here) <= 160
    end
  end

  test "every page says that we are not the TTC", %{conn: conn} do
    for path <- ["/", "/how-it-works", "/?demo=line1"] do
      page = conn |> get(path) |> html_response(200)
      # once on each page, with the words that the licence asks for
      assert length(String.split(page, "Slowronto is not affiliated with the TTC.")) == 2, path
      assert page =~ "Contains information licensed under the Open Government Licence – Toronto."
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
