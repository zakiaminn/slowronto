# Code Created by: Zaki Amin Ahmad
# December 27, 2026
# crawler_controller.ex
# Answers the two files that search engines ask for, they need the full address of the site in them

defmodule SlowrontoWeb.CrawlerController do
  # use the shared controller setup
  use SlowrontoWeb, :controller

  # answers /robots.txt
  # it blocks nothing, because search engines need the map and the code to see the page,
  # and they have to open a demo to read that they should leave it out
  def robots(conn, _params) do
    text(conn, """
    # Code Created by: Zaki Amin Ahmad
    # December 27, 2026
    # robots.txt
    # Tells search engines they can read the whole site, and where the list of pages is

    User-agent: *
    Allow: /

    Sitemap: #{url(~p"/sitemap.xml")}
    """)
  end

  # answers /sitemap.xml
  # there are no dates in it, because the news on the page changes all the time and Google stops
  # believing dates that do not fit
  def sitemap(conn, _params) do
    # one item for each page
    items = for address <- pages(), do: "  <url><loc>#{address}</loc></url>\n"

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, """
    <?xml version="1.0" encoding="UTF-8"?>
    <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    #{items}</urlset>
    """)
  end

  # every page that belongs in search results, a demo does not
  defp pages, do: [url(~p"/"), url(~p"/how-it-works")]
end
