# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# layouts.ex
# Loads the HTML that wraps around every page

defmodule SlowrontoWeb.Layouts do
  # use the shared HTML setup
  use SlowrontoWeb, :html

  # turn every template in the layouts folder into a function
  embed_templates "layouts/*"

  # tells search engines what the site is called, in the form that Google reads
  # there is no word about reviews or stars, because we have none
  defp site_name do
    %{
      "@context" => "https://schema.org",
      "@type" => "WebSite",
      "name" => "Slowronto",
      # what to show when the name is not clear enough
      "alternateName" => SlowrontoWeb.Endpoint.host(),
      "url" => url(~p"/")
    }
    # html_safe keeps a < in there from ending the script early
    |> Jason.encode!(escape: :html_safe)
    # it is safe now, so put it in the page as it is
    |> Phoenix.HTML.raw()
  end
end
