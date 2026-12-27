# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# safety_test.exs
# Checks what strangers can and cannot do with the site

defmodule SlowrontoWeb.SafetyTest do
  # use the shared page setup
  use SlowrontoWeb.ConnCase

  # reads one header of an answer
  defp header(conn, name), do: conn |> get_resp_header(name) |> List.first()

  test "everything we send has the safe headers", %{conn: conn} do
    # a page, data that is not ready yet, and a plain file
    for path <- ["/", "/map.json", "/robots.txt"] do
      answer = get(conn, path)
      # browsers must not guess what kind of file it is
      assert header(answer, "x-content-type-options") == "nosniff", path
      # only our own files may run, and no other site can put ours in a frame
      rules = header(answer, "content-security-policy")
      assert rules =~ "default-src 'self';", path
      assert rules =~ "frame-ancestors 'none'", path
      refute rules =~ "unsafe", path
    end
  end

  test "the page has no code or styles inside it, the browser would block them", %{conn: conn} do
    page = conn |> get("/") |> html_response(200)

    # every script comes from a file, the name of the site for search engines is data and never runs
    assert Regex.scan(~r/<script(?![^>]* src=)(?! type="application\/ld\+json">)/, page) == []
    # no styles in the page
    refute page =~ "<style"
    refute page =~ ~r/ style=/
    # no code in buttons and links
    refute page =~ ~r/ on[a-z]+=/
  end

  test "the page can open the live connection on our own address only", %{conn: conn} do
    rules = conn |> get("/") |> header("content-security-policy")
    # the same address as the site, but for live connections
    live = String.replace_prefix(SlowrontoWeb.Endpoint.url(), "http", "ws")
    assert rules =~ "connect-src 'self' #{live};"
  end

  test "we do not read what strangers send us", %{conn: conn} do
    conn = put_req_header(conn, "content-type", "application/json")
    # there is no form on the site, so there is nothing to post to
    assert conn |> post("/", ~s({"a": 1})) |> response(404)
    # broken JSON gets the same answer, because nobody looked at it
    assert conn |> post("/", "{") |> response(404)
  end

  test "a live connection only takes tiny messages" do
    # joining is about 40 letters, and a browser never sends more than that
    # there are two limits: a message in one piece, and one in many small pieces
    [{"/socket", _module, options}] = SlowrontoWeb.Endpoint.__sockets__()
    assert options[:websocket][:max_frame_size] == 1000
    pieces = SlowrontoWeb.Endpoint.config(:http)[:websocket_options]
    assert pieces[:max_fragmented_message_size] == 1000
  end
end
