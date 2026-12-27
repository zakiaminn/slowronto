# Code Created by: Zaki Amin Ahmad
# December 27, 2026
# words_test.exs
# Checks what the server writes into the home page about the subway

defmodule SlowrontoWeb.WordsTest do
  # these tests share one store so they run one at a time
  use SlowrontoWeb.ConnCase

  # catches what goes into the log
  import ExUnit.CaptureLog

  # shorter names for the modules we use
  alias Slowronto.Feeds.Store
  alias Slowronto.Schedule
  alias Slowronto.Schedule.Importer
  alias Slowronto.ScheduleZip
  alias Slowronto.Subway.Board
  alias SlowrontoWeb.Words

  # the list of things that can happen, server_words.test.ts checks the browser with the same one
  @cases Path.join(__DIR__, "../fixtures/words.json")
  # the real map that the browser tests use
  @map Path.join(__DIR__, "../../assets/test/fixtures/city_map.json")

  setup do
    # start every test with an empty store
    :ets.delete_all_objects(Store)
    {:ok, now: System.os_time(:second)}
  end

  # reads a file with names as atoms, like our own data has them
  defp read(path), do: path |> File.read!() |> Jason.decode!(keys: :atoms)

  # turns the text from the file into what the server has in memory
  defp in_memory(this) do
    %{
      ages: this.ages,
      old_after: 120,
      smallest_delay: 10,
      lines: Map.new(this.lines, fn {line, state} -> {"#{line}", String.to_atom(state)} end),
      delays: for(delay <- this.delays, do: %{delay | kind: String.to_atom(delay.kind)}),
      alerts: for(alert <- this.alerts, do: %{alert | effect: String.to_atom(alert.effect)})
    }
  end

  # puts a schedule, some news and an answer about the subway in place
  defp make_news(now, board, alerts \\ []) do
    Importer.import_file(ScheduleZip.make(first: "20261220", last: "20991231"), "v1")
    # the subway process asks for this all the time, and that makes the map
    {:ok, _} = Schedule.normal_now()
    Store.put_data(:subway_trips, [], now)
    Store.put_data(:subway_alerts, alerts, now)
    Store.put_data(:subway_now, Map.merge(Board.empty(), board), now)
  end

  test "the server says the same as the browser" do
    map = read(@map)
    cases = read(@cases)
    assert length(cases) > 10

    for this <- cases do
      said = Words.say(map, in_memory(this))
      assert said.headline == this.headline, this.name
      assert Enum.map(said.lines, & &1.state) == this.states, this.name
      assert Enum.map(said.lines, & &1.alerts) == this.alerts_said, this.name
      assert said.others == this.others, this.name
    end

    # every line has its number and both ends
    assert [%{line: "1", title: "Line 1, Finch to Vaughan Metropolitan Centre"} | _] =
             Words.say(map, in_memory(hd(cases))).lines
  end

  test "the page has the news in it before any code runs", %{conn: conn, now: now} do
    delay = %{kind: :slow, line: "1", from: "First", to: "Third", slowness: 2.4, minutes: 14}
    text = "Trains are slow at <b>Second</b>."
    alert = %{id: "a", effect: :other, text: text, lines: ["1"], stops: [], periods: []}
    make_news(now, %{lines: %{"1" => :slow}, delays: [delay]}, [alert, %{alert | lines: []}])

    page = conn |> get("/") |> html_response(200)
    said = "Line 1 is 14 minutes slower than normal between First and Third."
    # the sentence under the name, and the line in the list
    assert page =~ ~s(<p id="headline" role="status">#{said}</p>)
    assert page =~ ~r/id="line-1".*<h3>Line 1, First to Third<\/h3>\s*<p>#{said}<\/p>/s
    refute page =~ "Loading"
    # an alert is only ever text, also when there is code in it, and it is in both places
    assert length(String.split(page, "Trains are slow at &lt;b&gt;Second&lt;/b&gt;.")) == 3
    refute page =~ "<b>Second"
    # the part for other alerts can be seen
    assert page =~ ~s(<section id="other-alerts">)
  end

  test "search engines are asked not to quote the news", %{conn: conn, now: now} do
    make_news(now, %{lines: %{"1" => :normal}})
    page = conn |> get("/") |> html_response(200)

    # everything outside of the parts with this mark, they have no smaller parts of the same kind in the way
    [_, title] = Regex.run(~r/<div id="title" data-nosnippet>(.*?)<\/div>/s, page)

    [_, lines] =
      Regex.run(~r/<section id="all-lines" data-nosnippet>(.*?)<section id="about">/s, page)

    assert title =~ "No delays over 10 minutes on Line 1."
    assert lines =~ "No delays over 10 minutes."
    rest = page |> String.replace(title, "") |> String.replace(lines, "")
    refute rest =~ "No delays"
    # they may quote what does not change
    assert rest =~ "The city swells around the slow part"
  end

  test "a demo has no real news next to its made-up delay", %{conn: conn, now: now} do
    make_news(now, %{lines: %{"1" => :normal}})
    page = conn |> get("/?demo=line1") |> html_response(200)
    assert page =~ ~s(<p id="headline" role="status">Loading the map</p>)
    refute page =~ "No delays"
  end

  test "browsers do not keep a page with old news", %{conn: conn} do
    assert conn |> get("/") |> get_resp_header("cache-control") == ["no-store"]
  end

  test "the page opens when we know nothing", %{conn: conn} do
    page = conn |> get("/") |> html_response(200)
    assert page =~ "Waiting for live subway data."
    assert page =~ "Loading the lines"
    assert page =~ ~s(<section id="other-alerts" hidden>)
  end

  test "the page opens when the news makes no sense, and we hear about it", %{
    conn: conn,
    now: now
  } do
    # a delay without a line
    make_news(now, %{lines: %{"1" => :slow}, delays: [%{kind: :slow}]})

    log =
      capture_log(fn ->
        assert conn |> get("/") |> html_response(200) =~ "Waiting for live subway data."
      end)

    assert log =~ "could not write the news into the page"
  end

  test "the page never asks the database, so a busy one cannot slow it down", %{
    conn: conn,
    now: now
  } do
    make_news(now, %{lines: %{"1" => :normal}})
    # say each time something asks
    test = self()
    ask = fn _event, _times, _info, _ -> send(test, :asked) end
    :telemetry.attach("page asks", [:slowronto, :repo, :query], ask, nil)
    on_exit(fn -> :telemetry.detach("page asks") end)

    assert conn |> get("/") |> html_response(200) =~ "No delays over 10 minutes on Line 1."
    refute_received :asked
  end
end
