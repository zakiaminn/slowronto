# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# gtfs_file_test.exs
# Checks the zip reader

defmodule Slowronto.Schedule.GtfsFileTest do
  # these tests do not touch the database so they can run beside others
  use ExUnit.Case, async: true

  # shorter names for the modules we use
  alias Slowronto.Schedule.GtfsFile
  alias Slowronto.ScheduleZip

  # reads one made-up file out of a zip
  defp read(text, opts \\ []) do
    # put the text in a zip
    path = ScheduleZip.make(files: %{"test.txt" => text})
    # read it back as a list
    GtfsFile.open(path, fn zip -> zip |> GtfsFile.rows("test.txt", opts) |> Enum.to_list() end)
  end

  test "reads rows by column name" do
    # commas inside quotes are part of the value
    assert read("id,name\n1,\"a, b\"\n2,c\n") == [
             %{"id" => "1", "name" => "a, b"},
             %{"id" => "2", "name" => "c"}
           ]
  end

  test "handles a hidden mark, Windows line ends and a missing last line break" do
    # all three show up in real files
    assert read("\uFEFFid,name\r\n1,a\r\n2,b") == [
             %{"id" => "1", "name" => "a"},
             %{"id" => "2", "name" => "b"}
           ]
  end

  test "keeps only the ids we ask for, in any column" do
    # the text to read
    text = "id,name\n1,a\n2,b\n11,a\n"
    # by the first column, and 11 must not match 1
    assert [%{"id" => "1"}] = read(text, only: {"id", MapSet.new(["1"])})
    # by the second column
    assert [%{"id" => "1"}, %{"id" => "11"}] = read(text, only: {"name", MapSet.new(["a"])})
  end

  test "reads every row of a file bigger than one piece" do
    # about 2 MB, which arrives in many pieces that cut lines in half
    text = "id,name\n" <> Enum.map_join(1..100_000, "", &"#{&1},some name #{&1}\n")
    # read it
    rows = read(text)
    # nothing lost
    assert length(rows) == 100_000
    # nothing mixed up
    assert Enum.all?(rows, &(&1["name"] == "some name #{&1["id"]}"))
  end

  test "stops on a broken row" do
    # the second row has a value missing
    assert_raise RuntimeError, ~r/broken row/, fn -> read("id,name\n1,a\n2\n") end
  end
end
