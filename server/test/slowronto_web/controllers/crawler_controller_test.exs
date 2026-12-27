# Code Created by: Zaki Amin Ahmad
# December 27, 2026
# crawler_controller_test.exs
# Checks the files that search engines ask for

defmodule SlowrontoWeb.CrawlerControllerTest do
  # use the shared page setup
  use SlowrontoWeb.ConnCase

  # every address in the sitemap
  defp addresses(conn) do
    file = conn |> get("/sitemap.xml") |> response(200)
    # search engines do not read it when anything comes before this
    assert String.starts_with?(file, ~s(<?xml version="1.0" encoding="UTF-8"?>\n<urlset ))
    for [address] <- Regex.scan(~r/<loc>([^<]*)</, file, capture: :all_but_first), do: address
  end

  test "robots.txt lets search engines in and says where the sitemap is", %{conn: conn} do
    conn = get(conn, "/robots.txt")
    file = response(conn, 200)
    # they only read it as plain text
    assert response_content_type(conn, :text) =~ "charset=utf-8"
    # it is for all of them
    assert file =~ ~r/^User-agent: \*$/m
    # nothing is blocked, not even the map and the demo
    refute file =~ ~r/^disallow/im
    # the sitemap has to be a full address
    assert file =~ "\nSitemap: #{SlowrontoWeb.Endpoint.url()}/sitemap.xml\n"
  end

  test "the sitemap has the pages that belong in search, and each one agrees", %{conn: conn} do
    assert response_content_type(get(conn, "/sitemap.xml"), :xml)
    addresses = addresses(conn)
    # the home page is there, and nothing twice
    assert (SlowrontoWeb.Endpoint.url() <> "/") in addresses
    assert addresses == Enum.uniq(addresses)

    for address <- addresses do
      # no demos and no other extra parts
      assert %URI{path: path, query: nil} = URI.parse(address)
      page = conn |> get(path) |> html_response(200)
      # the page gives the same address for itself, and does not ask to be left out
      assert page =~ ~s(<link rel="canonical" href="#{address}">), address
      refute page =~ "noindex", address
    end
  end

  test "people can get to every page in the sitemap from the home page", %{conn: conn} do
    home = conn |> get("/") |> html_response(200)

    for address <- addresses(conn), %{path: path} = URI.parse(address), path != "/" do
      assert home =~ ~s(<a href="#{path}">), path
    end
  end

  test "they answer whatever kind of file is asked for", %{conn: conn} do
    # some search engines only ask for web pages, and some for anything
    for kind <- ["text/html", "*/*", "application/xml", "text/plain"],
        path <- ["/robots.txt", "/sitemap.xml"] do
      assert conn |> put_req_header("accept", kind) |> get(path) |> response(200), path
    end
  end
end
